import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_progress_bar.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';
import 'package:novelai_harness/ui/core/widgets/stable_scrollbar.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_controls.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_list_models.dart';
import 'package:novelai_harness/ui/features/studio/widgets/session_list/session_tile_surface.dart';

typedef SessionCardContextMenuCallback =
    void Function(
      BuildContext anchorContext,
      SessionInfo session,
      Offset position,
    );

/// 会话列表主体（空状态 / 按时间分组的列表 + 稳定滚动条，纯参数驱动）
class SessionListBody extends StatelessWidget {
  final ScrollController scrollController;
  final List<SessionInfo> filtered;
  final String? currentId;
  final DateTime todayStart;
  final EdgeInsets listPadding;
  final double emptyTopInset;
  final bool hasActiveFilter;
  final bool compact;
  final bool selecting;
  final bool busy;
  final Set<String> selectedIds;
  final ValueChanged<SessionInfo> onTapSession;
  final ValueChanged<String> onEnterBatchWith;
  final ValueChanged<String> onToggleSelected;
  final SessionCardContextMenuCallback onShowSessionContextMenu;

  const SessionListBody({
    super.key,
    required this.scrollController,
    required this.filtered,
    required this.currentId,
    required this.todayStart,
    required this.listPadding,
    this.emptyTopInset = 0,
    required this.hasActiveFilter,
    required this.compact,
    required this.selecting,
    required this.busy,
    required this.selectedIds,
    required this.onTapSession,
    required this.onEnterBatchWith,
    required this.onToggleSelected,
    required this.onShowSessionContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (filtered.isEmpty) {
      return Padding(
        padding: EdgeInsets.only(top: emptyTopInset),
        child: AppEmptyState(
          icon: Icons.chat_bubble_outline_rounded,
          iconSize: 32,
          title: hasActiveFilter
              ? l10n.sessionNoMatchingTitle
              : l10n.sessionEmptyTitle,
          isCompact: true,
        ),
      );
    }

    final entries = buildGroupedSessionEntries(filtered, l10n, todayStart);
    final theme = ScrollbarTheme.of(context);
    final list = ListView.builder(
      controller: scrollController,
      padding: listPadding,
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return switch (entry) {
          SessionGroupHeader(:final label, :final isFirst) => Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.xs,
              isFirst ? 2 : AppSpacing.md,
              AppSpacing.xs,
              6,
            ),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
                color: context.colors.textMuted,
              ),
            ),
          ),
          SessionItemEntry(:final session) => Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: SessionTileCard(
              session: session,
              compact: compact,
              isCurrent: session.id == currentId,
              selecting: selecting,
              isSelectedInBatch: selecting && selectedIds.contains(session.id),
              busy: busy,
              onShowContextMenu: selecting || busy
                  ? null
                  : (anchorCtx, pos) =>
                        onShowSessionContextMenu(anchorCtx, session, pos),
              onLongPress: selecting || busy
                  ? null
                  : () => onEnterBatchWith(session.id),
              onToggleSelect: busy ? null : () => onToggleSelected(session.id),
              onTap: busy ? null : () => onTapSession(session),
            ),
          ),
        };
      },
    );

    return StableScrollbar(
      controller: scrollController,
      thumbColor: theme.thumbColor?.resolve({}),
      thickness: theme.thickness?.resolve({}),
      radius: theme.radius,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: list,
      ),
    );
  }
}

/// 移动端全出血 3-Shape 毛玻璃舞台布局（纯参数驱动）
class SessionListCompactLayout extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final ScrollController scrollController;
  final List<SessionInfo> sessions;
  final List<SessionInfo> filtered;
  final List<SessionFilterOption> filterOptions;
  final SessionFilter activeFilter;
  final bool hasActiveFilter;
  final String? currentId;
  final DateTime todayStart;
  final bool selecting;
  final bool busy;
  final bool showBusyVisual;
  final Set<String> selectedIds;
  final VoidCallback onBack;
  final VoidCallback onToggleSelecting;
  final VoidCallback onCreateNewSession;
  final ValueChanged<SessionFilter> onSelectFilter;
  final ValueChanged<bool> onToggleSelectAll;
  final VoidCallback onInvertSelection;
  final VoidCallback onDeleteSelected;
  final ValueChanged<SessionInfo> onTapSession;
  final ValueChanged<String> onEnterBatchWith;
  final ValueChanged<String> onToggleSelected;
  final SessionCardContextMenuCallback onShowSessionContextMenu;

  const SessionListCompactLayout({
    super.key,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.scrollController,
    required this.sessions,
    required this.filtered,
    required this.filterOptions,
    required this.activeFilter,
    required this.hasActiveFilter,
    required this.currentId,
    required this.todayStart,
    required this.selecting,
    required this.busy,
    required this.showBusyVisual,
    required this.selectedIds,
    required this.onBack,
    required this.onToggleSelecting,
    required this.onCreateNewSession,
    required this.onSelectFilter,
    required this.onToggleSelectAll,
    required this.onInvertSelection,
    required this.onDeleteSelected,
    required this.onTapSession,
    required this.onEnterBatchWith,
    required this.onToggleSelected,
    required this.onShowSessionContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final keyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;
    final hasFilters = filterOptions.isNotEmpty;
    final topReserve =
        mediaPadding.top +
        106.0 +
        (hasFilters ? 38.0 : 0.0) +
        (selecting ? 48.0 : 0.0) +
        (showBusyVisual ? 6.0 : 0.0);
    final bottomReserve = mediaPadding.bottom + (keyboardVisible ? 16.0 : 24.0);

    return ColoredBox(
      color: colors.cardBackground,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: SessionListBody(
              scrollController: scrollController,
              filtered: filtered,
              currentId: currentId,
              todayStart: todayStart,
              listPadding: EdgeInsets.fromLTRB(
                14,
                topReserve,
                14,
                bottomReserve,
              ),
              emptyTopInset: topReserve,
              hasActiveFilter: hasActiveFilter,
              compact: true,
              selecting: selecting,
              busy: busy,
              selectedIds: selectedIds,
              onTapSession: onTapSession,
              onEnterBatchWith: onEnterBatchWith,
              onToggleSelected: onToggleSelected,
              onShowSessionContextMenu: onShowSessionContextMenu,
            ),
          ),

          // 顶部柔和渐隐遮罩 + 无底悬浮毛玻璃导航 + 搜索栏 + 筛选条 + 批量选择条
          Positioned.fill(
            child: AppFloatingHeaderScrim(
              scrimHeight: topReserve + 8,
              stops: const [0.0, 0.84, 1.0],
              midStopAlpha: 0.94,
              header: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      AppSpacing.sm,
                      AppSpacing.md,
                      0,
                    ),
                    child: Row(
                      children: [
                        AppIconButton(
                          icon: Icons.arrow_back_rounded,
                          tooltip: l10n.sessionBackTooltip,
                          size: 36,
                          iconSize: 18,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.glass,
                          onPressed: showBusyVisual ? null : onBack,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  l10n.sessionTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              if (sessions.isNotEmpty) ...[
                                const SizedBox(width: 6),
                                AppBadge.pill(
                                  label: '${sessions.length}',
                                  variant: AppBadgeVariant.neutral,
                                  fontSize: 10.5,
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        if (sessions.isNotEmpty) ...[
                          AppIconButton(
                            icon: selecting
                                ? Icons.close_rounded
                                : Icons.checklist_rounded,
                            tooltip: selecting
                                ? l10n.sessionCancel
                                : l10n.sessionManage,
                            size: 36,
                            iconSize: 18,
                            radius: AppRadius.pill,
                            iconColor: selecting ? colors.primary : null,
                            variant: AppIconButtonVariant.glass,
                            onPressed: showBusyVisual
                                ? null
                                : onToggleSelecting,
                          ),
                          const SizedBox(width: 6),
                        ],
                        AppActionButton(
                          icon: Icons.add_rounded,
                          label: l10n.sessionNew,
                          variant: AppActionButtonVariant.primary,
                          iconSize: 15,
                          height: 36,
                          radius: AppRadius.pill,
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                          ),
                          onPressed: showBusyVisual ? null : onCreateNewSession,
                        ),
                      ],
                    ),
                  ),

                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpacing.md,
                      10,
                      AppSpacing.md,
                      0,
                    ),
                    child: AppSearchField(
                      controller: searchController,
                      hintText: l10n.sessionSearchHint,
                      height: 38,
                      fontSize: 13,
                      radius: AppRadius.pill,
                      onChanged: onSearchChanged,
                      onClear: onSearchClear,
                    ),
                  ),

                  if (hasFilters)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: SessionFilterChipsBar(
                        options: filterOptions,
                        activeFilter: activeFilter,
                        horizontalPadding: 12,
                        disabled: busy,
                        onSelectFilter: onSelectFilter,
                      ),
                    ),

                  // 批量选择条：采用与搜索栏一致的无外阴影柔底药丸，避免展开裁剪时阴影被硬切
                  AppPanelReveal(
                    visible: selecting,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    enableBlur: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.sm,
                        AppSpacing.md,
                        2,
                      ),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.md,
                          vertical: AppSpacing.xs,
                        ),
                        decoration: BoxDecoration(
                          color: colors.elevatedBackground,
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          border: Border.all(color: colors.borderDefault),
                        ),
                        child: SessionBatchControlsRow(
                          filtered: filtered,
                          selectedIds: selectedIds,
                          checkboxSize: 18,
                          busy: busy,
                          onToggleSelectAll: onToggleSelectAll,
                          onInvertSelection: onInvertSelection,
                          onDeleteSelected: onDeleteSelected,
                        ),
                      ),
                    ),
                  ),

                  if (showBusyVisual)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: AppProgressBar(value: null, height: 2),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 桌面端卡片形态：对齐 AgentChatCard 顶部节奏，搜索与管理合一、筛选与批量联动（纯参数驱动）
class SessionListDesktopLayout extends StatelessWidget {
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final ScrollController scrollController;
  final List<SessionInfo> sessions;
  final List<SessionInfo> filtered;
  final List<SessionFilterOption> filterOptions;
  final SessionFilter activeFilter;
  final bool hasActiveFilter;
  final String? currentId;
  final DateTime todayStart;
  final bool selecting;
  final bool busy;
  final bool showBusyVisual;
  final Set<String> selectedIds;
  final VoidCallback onBack;
  final VoidCallback onToggleSelecting;
  final VoidCallback onCreateNewSession;
  final ValueChanged<SessionFilter> onSelectFilter;
  final ValueChanged<bool> onToggleSelectAll;
  final VoidCallback onInvertSelection;
  final VoidCallback onDeleteSelected;
  final ValueChanged<SessionInfo> onTapSession;
  final ValueChanged<String> onEnterBatchWith;
  final ValueChanged<String> onToggleSelected;
  final SessionCardContextMenuCallback onShowSessionContextMenu;

  const SessionListDesktopLayout({
    super.key,
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.scrollController,
    required this.sessions,
    required this.filtered,
    required this.filterOptions,
    required this.activeFilter,
    required this.hasActiveFilter,
    required this.currentId,
    required this.todayStart,
    required this.selecting,
    required this.busy,
    required this.showBusyVisual,
    required this.selectedIds,
    required this.onBack,
    required this.onToggleSelecting,
    required this.onCreateNewSession,
    required this.onSelectFilter,
    required this.onToggleSelectAll,
    required this.onInvertSelection,
    required this.onDeleteSelected,
    required this.onTapSession,
    required this.onEnterBatchWith,
    required this.onToggleSelected,
    required this.onShowSessionContextMenu,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasFilters = filterOptions.isNotEmpty;

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.cardBackground,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 顶部导航栏（无硬底线）
          SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                children: [
                  AppIconButton(
                    icon: Icons.arrow_back_rounded,
                    tooltip: l10n.sessionBackTooltip,
                    size: 28,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: showBusyVisual ? null : onBack,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Row(
                      children: [
                        Flexible(
                          child: AppIconLabel(
                            leading: Icon(
                              Icons.forum_outlined,
                              size: 15,
                              color: colors.primary,
                            ),
                            label: l10n.sessionTitle,
                            gap: 6,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                        ),
                        if (sessions.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          AppBadge.pill(
                            label: '${sessions.length}',
                            variant: AppBadgeVariant.neutral,
                            fontSize: 10,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppActionButton(
                    icon: Icons.add_rounded,
                    label: l10n.sessionNew,
                    variant: AppActionButtonVariant.primary,
                    iconSize: 14,
                    height: 28,
                    radius: AppRadius.pill,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    onPressed: showBusyVisual ? null : onCreateNewSession,
                  ),
                ],
              ),
            ),
          ),

          // 搜索与批量管理合一工具行
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              6,
              AppSpacing.md,
              AppSpacing.xs,
            ),
            child: Row(
              children: [
                Expanded(
                  child: AppSearchField(
                    controller: searchController,
                    hintText: l10n.sessionSearchHint,
                    height: 34,
                    fontSize: 12.5,
                    radius: AppRadius.lg,
                    onChanged: onSearchChanged,
                    onClear: onSearchClear,
                  ),
                ),
                if (sessions.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  SessionManageTogglePill(
                    selecting: selecting,
                    label: selecting ? l10n.sessionCancel : l10n.sessionManage,
                    onTap: showBusyVisual ? null : onToggleSelecting,
                  ),
                ],
              ],
            ),
          ),

          // 条件筛选胶囊条（空会话 / 时间范围 / 模型）
          if (hasFilters)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xs, bottom: 2),
              child: SessionFilterChipsBar(
                options: filterOptions,
                activeFilter: activeFilter,
                horizontalPadding: 12,
                disabled: busy,
                onSelectFilter: onSelectFilter,
              ),
            ),

          if (hasActiveFilter && !selecting)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                2,
                AppSpacing.lg,
                2,
              ),
              child: Text(
                '${filtered.length} / ${sessions.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ),

          // 批量选择条（位于列表上方保证全选复选框顺序一致）
          AppPanelReveal(
            visible: selecting,
            openDuration: AppMotionDurations.fast,
            closeDuration: AppMotionDurations.quick,
            enableBlur: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xs,
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: colors.elevatedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: SessionBatchControlsRow(
                  filtered: filtered,
                  selectedIds: selectedIds,
                  checkboxSize: 16,
                  busy: busy,
                  onToggleSelectAll: onToggleSelectAll,
                  onInvertSelection: onInvertSelection,
                  onDeleteSelected: onDeleteSelected,
                ),
              ),
            ),
          ),

          if (showBusyVisual)
            const AppProgressBar(value: null, height: 2, radius: 0),

          Expanded(
            child: Stack(
              children: [
                SessionListBody(
                  scrollController: scrollController,
                  filtered: filtered,
                  currentId: currentId,
                  todayStart: todayStart,
                  listPadding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    10,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  hasActiveFilter: hasActiveFilter,
                  compact: false,
                  selecting: selecting,
                  busy: busy,
                  selectedIds: selectedIds,
                  onTapSession: onTapSession,
                  onEnterBatchWith: onEnterBatchWith,
                  onToggleSelected: onToggleSelected,
                  onShowSessionContextMenu: onShowSessionContextMenu,
                ),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AppEdgeScrim(side: AppEdgeScrimSide.top, height: 18),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
