import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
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
  final List<SessionListEntry> entries;
  final String? currentId;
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
    required this.entries,
    required this.currentId,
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
    if (entries.isEmpty) {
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

    final theme = ScrollbarTheme.of(context);
    final list = ListView.builder(
      controller: scrollController,
      padding: listPadding,
      itemCount: entries.length,
      itemBuilder: (context, index) {
        final entry = entries[index];
        return switch (entry) {
          SessionGroupHeader(:final bucket, :final label, :final isFirst) =>
            Padding(
              key: ValueKey('session_group_${bucket.name}'),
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
            key: ValueKey('session_item_${session.id}'),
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

/// 移动端与桌面端会话列表布局共享的不可变输入集合
@immutable
class SessionListLayoutProps {
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchClear;
  final ScrollController scrollController;
  final List<SessionInfo> sessions;
  final List<SessionInfo> filtered;
  final List<SessionListEntry> entries;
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

  const SessionListLayoutProps({
    required this.searchController,
    required this.onSearchChanged,
    required this.onSearchClear,
    required this.scrollController,
    required this.sessions,
    required this.filtered,
    required this.entries,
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
}

/// 移动端全出血 3-Shape 毛玻璃舞台布局（纯参数驱动）
class SessionListCompactLayout extends StatefulWidget {
  final SessionListLayoutProps props;

  const SessionListCompactLayout({super.key, required this.props});

  @override
  State<SessionListCompactLayout> createState() =>
      _SessionListCompactLayoutState();
}

class _SessionListCompactLayoutState extends State<SessionListCompactLayout> {
  final BackdropKey _backdropKey = BackdropKey();
  final AppFloatingDockMotionController _blurMotionController =
      AppFloatingDockMotionController();

  @override
  void dispose() {
    _blurMotionController.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        notification.scrollDelta != null &&
        notification.scrollDelta != 0) {
      _blurMotionController.pulseMotion();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final props = widget.props;
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final hasFilters = props.filterOptions.isNotEmpty;
    final targetTopReserve =
        mediaPadding.top +
        106.0 +
        (hasFilters ? 38.0 : 0.0) +
        (props.selecting ? 48.0 : 0.0) +
        (props.showBusyVisual ? 6.0 : 0.0);

    final headerColumn = Column(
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
                tooltip: l10n.rewindBackAction,
                size: 36,
                iconSize: 18,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.glass,
                onPressed: props.showBusyVisual ? null : props.onBack,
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
                    if (props.sessions.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      AppBadge.pill(
                        label: '${props.sessions.length}',
                        variant: AppBadgeVariant.neutral,
                        fontSize: 10.5,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              if (props.sessions.isNotEmpty) ...[
                AppIconButton(
                  icon: props.selecting
                      ? Icons.close_rounded
                      : Icons.checklist_rounded,
                  tooltip: props.selecting ? l10n.cancel : l10n.sessionManage,
                  size: 36,
                  iconSize: 18,
                  radius: AppRadius.pill,
                  iconColor: props.selecting ? colors.primary : null,
                  variant: AppIconButtonVariant.glass,
                  onPressed: props.showBusyVisual
                      ? null
                      : props.onToggleSelecting,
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
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                onPressed: props.showBusyVisual
                    ? null
                    : props.onCreateNewSession,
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
            controller: props.searchController,
            hintText: l10n.sessionSearchHint,
            height: 38,
            fontSize: 13,
            radius: AppRadius.pill,
            onChanged: props.onSearchChanged,
            onClear: props.onSearchClear,
          ),
        ),

        if (hasFilters)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: SessionFilterChipsBar(
              options: props.filterOptions,
              activeFilter: props.activeFilter,
              horizontalPadding: 12,
              disabled: props.busy,
              onSelectFilter: props.onSelectFilter,
            ),
          ),

        // 批量选择条：采用与搜索栏一致的无外阴影柔底药丸，避免展开裁剪时阴影被硬切
        AppPanelReveal(
          visible: props.selecting,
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
                filtered: props.filtered,
                selectedIds: props.selectedIds,
                checkboxSize: 18,
                busy: props.busy,
                onToggleSelectAll: props.onToggleSelectAll,
                onInvertSelection: props.onInvertSelection,
                onDeleteSelected: props.onDeleteSelected,
              ),
            ),
          ),
        ),

        if (props.showBusyVisual)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: AppProgressBar(value: null, height: 2),
          ),
      ],
    );

    return BackdropGroup(
      backdropKey: _backdropKey,
      child: AppFloatingDockBlurScope(
        suspendBlur: _blurMotionController,
        controller: _blurMotionController,
        blurPills: false,
        child: NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: ColoredBox(
            color: colors.cardBackground,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: targetTopReserve),
              duration: AppMotion.resolveDuration(
                context,
                props.selecting
                    ? AppMotionDurations.fast
                    : AppMotionDurations.quick,
              ),
              curve: AppMotionCurves.smoothOut,
              child: headerColumn,
              builder: (context, animatedTopReserve, header) {
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: Builder(
                        builder: (insetsContext) {
                          final keyboardVisible =
                              MediaQuery.viewInsetsOf(insetsContext).bottom > 0;
                          final bottomReserve =
                              mediaPadding.bottom +
                              (keyboardVisible ? 16.0 : 24.0);
                          return SessionListBody(
                            scrollController: props.scrollController,
                            entries: props.entries,
                            currentId: props.currentId,
                            listPadding: EdgeInsets.fromLTRB(
                              14,
                              animatedTopReserve,
                              14,
                              bottomReserve,
                            ),
                            emptyTopInset: animatedTopReserve,
                            hasActiveFilter: props.hasActiveFilter,
                            compact: true,
                            selecting: props.selecting,
                            busy: props.busy,
                            selectedIds: props.selectedIds,
                            onTapSession: props.onTapSession,
                            onEnterBatchWith: props.onEnterBatchWith,
                            onToggleSelected: props.onToggleSelected,
                            onShowSessionContextMenu:
                                props.onShowSessionContextMenu,
                          );
                        },
                      ),
                    ),

                    // 顶部柔和渐隐遮罩 + 无底悬浮毛玻璃导航 + 搜索栏 + 筛选条 + 批量选择条
                    Positioned.fill(
                      child: AppFloatingHeaderScrim(
                        scrimHeight: animatedTopReserve + 8,
                        stops: const [0.0, 0.84, 1.0],
                        midStopAlpha: 0.94,
                        header: header!,
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// 桌面端卡片形态：对齐 AgentChatCard 顶部节奏，搜索与管理合一、筛选与批量联动（纯参数驱动）
class SessionListDesktopLayout extends StatelessWidget {
  final SessionListLayoutProps props;

  const SessionListDesktopLayout({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasFilters = props.filterOptions.isNotEmpty;

    return Material(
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
                    tooltip: l10n.rewindBackAction,
                    size: 28,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.ghost,
                    onPressed: props.showBusyVisual ? null : props.onBack,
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
                        if (props.sessions.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          AppBadge.pill(
                            label: '${props.sessions.length}',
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
                    onPressed: props.showBusyVisual
                        ? null
                        : props.onCreateNewSession,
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
                    controller: props.searchController,
                    hintText: l10n.sessionSearchHint,
                    height: 34,
                    fontSize: 12.5,
                    radius: AppRadius.lg,
                    onChanged: props.onSearchChanged,
                    onClear: props.onSearchClear,
                  ),
                ),
                if (props.sessions.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  SessionManageTogglePill(
                    selecting: props.selecting,
                    label: props.selecting ? l10n.cancel : l10n.sessionManage,
                    onTap: props.showBusyVisual
                        ? null
                        : props.onToggleSelecting,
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
                options: props.filterOptions,
                activeFilter: props.activeFilter,
                horizontalPadding: 12,
                disabled: props.busy,
                onSelectFilter: props.onSelectFilter,
              ),
            ),

          if (props.hasActiveFilter && !props.selecting)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.lg,
                2,
                AppSpacing.lg,
                2,
              ),
              child: Text(
                '${props.filtered.length} / ${props.sessions.length}',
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
            visible: props.selecting,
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
                  filtered: props.filtered,
                  selectedIds: props.selectedIds,
                  checkboxSize: 16,
                  busy: props.busy,
                  onToggleSelectAll: props.onToggleSelectAll,
                  onInvertSelection: props.onInvertSelection,
                  onDeleteSelected: props.onDeleteSelected,
                ),
              ),
            ),
          ),

          if (props.showBusyVisual)
            const AppProgressBar(value: null, height: 2, radius: 0),

          Expanded(
            child: Stack(
              children: [
                SessionListBody(
                  scrollController: props.scrollController,
                  entries: props.entries,
                  currentId: props.currentId,
                  listPadding: const EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    10,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  hasActiveFilter: props.hasActiveFilter,
                  compact: false,
                  selecting: props.selecting,
                  busy: props.busy,
                  selectedIds: props.selectedIds,
                  onTapSession: props.onTapSession,
                  onEnterBatchWith: props.onEnterBatchWith,
                  onToggleSelected: props.onToggleSelected,
                  onShowSessionContextMenu: props.onShowSessionContextMenu,
                ),
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: AppEdgeScrim(
                    side: AppEdgeScrimSide.top,
                    height: AppEdgeScrim.heightSm,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
