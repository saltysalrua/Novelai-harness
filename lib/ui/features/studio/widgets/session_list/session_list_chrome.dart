import 'package:flutter/material.dart';

import 'package:novelai_harness/data/models/session_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_header_scrim.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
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
                AppSpacing.sm,
                isFirst ? AppSpacing.xs : AppSpacing.md,
                AppSpacing.sm,
                AppSpacing.xs,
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
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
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

/// 移动端全出血极简布局（搜索 + 筛选 + 多选收拢为单行）
class SessionListCompactLayout extends StatelessWidget {
  static final ValueNotifier<bool> _neverSuspendBlur = ValueNotifier<bool>(
    false,
  );

  final SessionListLayoutProps props;

  const SessionListCompactLayout({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final mediaPadding = MediaQuery.paddingOf(context);
    final hasFilters = props.filterOptions.isNotEmpty;
    final targetTopReserve =
        mediaPadding.top +
        104.0 +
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
                variant: AppIconButtonVariant.floating,
                backgroundColor: colors.elevatedBackground,
                onPressed: props.showBusyVisual ? null : props.onBack,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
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
              const SizedBox(width: AppSpacing.sm),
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

        // 搜索 + 筛选 + 批量管理合一单行工具栏
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: AppSearchField(
                  controller: props.searchController,
                  hintText: l10n.sessionSearchHint,
                  height: 36,
                  fontSize: 13,
                  radius: AppRadius.pill,
                  onChanged: props.onSearchChanged,
                  onClear: props.onSearchClear,
                ),
              ),
              if (hasFilters) ...[
                const SizedBox(width: AppSpacing.xs),
                SessionFilterButton(
                  options: props.filterOptions,
                  activeFilter: props.activeFilter,
                  height: 36,
                  disabled: props.busy,
                  onSelectFilter: props.onSelectFilter,
                ),
              ],
              if (props.sessions.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                SessionManageToggleButton(
                  selecting: props.selecting,
                  size: 36,
                  tooltip: props.selecting ? l10n.cancel : l10n.sessionManage,
                  onTap: props.showBusyVisual ? null : props.onToggleSelecting,
                ),
              ],
            ],
          ),
        ),

        // 批量选择条（仅选择模式下展开）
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
              0,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: colors.borderSubtle),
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
            padding: EdgeInsets.only(top: AppSpacing.xs),
            child: AppProgressBar(value: null, height: 2),
          ),
      ],
    );

    return AppFloatingDockBlurScope(
      suspendBlur: _neverSuspendBlur,
      blurPills: false,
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
                          mediaPadding.bottom + (keyboardVisible ? 16.0 : 24.0);
                      return SessionListBody(
                        scrollController: props.scrollController,
                        entries: props.entries,
                        currentId: props.currentId,
                        listPadding: EdgeInsets.fromLTRB(
                          AppSpacing.md,
                          animatedTopReserve,
                          AppSpacing.md,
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
                Positioned.fill(
                  child: AppFloatingHeaderScrim(
                    scrimHeight: animatedTopReserve + AppSpacing.sm,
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
    );
  }
}

/// 桌面端极简形态：与移动端保持完全同源的 36px 悬浮顶栏 + 单行搜索筛选条 + 平滑顶部渐隐遮罩
class SessionListDesktopLayout extends StatelessWidget {
  final SessionListLayoutProps props;

  const SessionListDesktopLayout({super.key, required this.props});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final hasFilters = props.filterOptions.isNotEmpty;
    final targetTopReserve =
        100.0 +
        (props.selecting ? 46.0 : 0.0) +
        (props.showBusyVisual ? 6.0 : 0.0);

    final headerColumn = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 顶部导航栏（与主对话、历史回溯、移动端统一 36px 正圆无框色阶悬浮按钮）
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              AppIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip: l10n.rewindBackAction,
                size: 36,
                iconSize: 18,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.floating,
                backgroundColor: colors.elevatedBackground,
                onPressed: props.showBusyVisual ? null : props.onBack,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  l10n.sessionTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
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

        // 搜索 + 筛选 + 批量管理合一单行工具栏（统一 36px 高度与色阶）
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            0,
          ),
          child: Row(
            children: [
              Expanded(
                child: AppSearchField(
                  controller: props.searchController,
                  hintText: l10n.sessionSearchHint,
                  height: 36,
                  fontSize: 13,
                  radius: AppRadius.pill,
                  onChanged: props.onSearchChanged,
                  onClear: props.onSearchClear,
                ),
              ),
              if (hasFilters) ...[
                const SizedBox(width: AppSpacing.xs),
                SessionFilterButton(
                  options: props.filterOptions,
                  activeFilter: props.activeFilter,
                  height: 36,
                  disabled: props.busy,
                  onSelectFilter: props.onSelectFilter,
                ),
              ],
              if (props.sessions.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                SessionManageToggleButton(
                  selecting: props.selecting,
                  size: 36,
                  tooltip: props.selecting ? l10n.cancel : l10n.sessionManage,
                  onTap: props.showBusyVisual ? null : props.onToggleSelecting,
                ),
              ],
            ],
          ),
        ),

        // 批量选择条（仅批量管理模式展开）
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
              0,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                border: Border.all(color: colors.borderSubtle),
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
          const Padding(
            padding: EdgeInsets.only(top: AppSpacing.xs),
            child: AppProgressBar(value: null, height: 2, radius: 0),
          ),
      ],
    );

    return Material(
      color: colors.cardBackground,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: targetTopReserve),
        duration: AppMotion.resolveDuration(
          context,
          props.selecting ? AppMotionDurations.fast : AppMotionDurations.quick,
        ),
        curve: AppMotionCurves.smoothOut,
        child: headerColumn,
        builder: (context, animatedTopReserve, header) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: SessionListBody(
                  scrollController: props.scrollController,
                  entries: props.entries,
                  currentId: props.currentId,
                  listPadding: EdgeInsets.fromLTRB(
                    AppSpacing.md,
                    animatedTopReserve,
                    AppSpacing.md,
                    AppSpacing.md,
                  ),
                  emptyTopInset: animatedTopReserve,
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
              ),
              Positioned.fill(
                child: AppFloatingHeaderScrim(
                  scrimHeight: animatedTopReserve + AppSpacing.sm,
                  stops: const [0.0, 0.84, 1.0],
                  midStopAlpha: 0.94,
                  useSafeArea: false,
                  header: header!,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
