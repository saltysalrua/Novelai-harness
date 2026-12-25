part of '../prompt_library_view.dart';

/// 词库画廊顶栏、分类导航、系列筛选横幅与整理工具栏分部
extension _PromptLibraryToolbar on _PromptLibraryViewState {
  Widget _buildHeader(BuildContext context, int totalCount) {
    return _PromptLibraryHeaderBar(
      totalCount: totalCount,
      compact: widget.compact,
      searchController: _searchController,
      onSearchChanged: _applySearchQuery,
      onExpandSidebar: widget.onExpandSidebar,
      buildCloseButton: (ctx, isCompact) => widget.onClose != null
          ? _buildCloseButton(ctx, compact: isCompact)
          : null,
      buildActions: (ctx, isCompact) => [
        _buildSortControl(ctx, compact: isCompact),
        _buildGroupSeriesToggleButton(ctx, compact: isCompact),
        _buildOrganizerLogToggleButton(ctx, compact: isCompact),
        _buildSyncButton(ctx, compact: isCompact),
        SizedBox(width: isCompact ? 6 : 8),
        _buildManageMenu(ctx, compact: isCompact),
        SizedBox(width: isCompact ? 6 : 8),
        _buildNewComboButton(ctx, compact: isCompact),
      ],
    );
  }

  Widget _buildCategoryBar(
    BuildContext context,
    List<String> categories,
    Map<String, int> counts, {
    required int inboxCount,
  }) {
    return _PromptLibraryCategoryBar(
      categories: categories,
      counts: counts,
      inboxCount: inboxCount,
      selectedCategory: _selectedCategory,
      getCategoryIcon: _getCategoryIcon,
      onCategoryChanged: (cat) {
        _mutateState(() {
          _selectedCategory = cat;
          if (cat == _PromptLibraryViewState._inboxCategorySentinel) {
            _activeSeriesFilter = null;
          }
        });
        if (_gridScrollController.hasClients) {
          _gridScrollController.jumpTo(0);
        }
      },
    );
  }

  /// 进入某系列钻取后的顶部面包屑与快捷操作条
  Widget _buildActiveSeriesBanner(
    BuildContext context,
    String seriesName,
    int memberCount,
  ) {
    return _PromptLibraryActiveSeriesBanner(
      seriesName: seriesName,
      memberCount: memberCount,
      onClearSeries: () {
        _mutateState(() => _activeSeriesFilter = null);
        if (_gridScrollController.hasClients) {
          _gridScrollController.jumpTo(0);
        }
      },
      onSendToAgent: () => _sendSeriesToAgent(seriesName),
      onManageMembers: () =>
          _manageSeriesMembers(initialSeriesName: seriesName),
      onRename: () => _renameSeries(seriesName),
      onDissolve: () => _confirmDissolveSeries(seriesName),
    );
  }

  String _sortModeLabel(BuildContext context, PromptLibrarySortMode mode) {
    final l10n = context.l10n;
    return switch (mode) {
      PromptLibrarySortMode.newest => l10n.librarySortNewest,
      PromptLibrarySortMode.oldest => l10n.librarySortOldest,
      PromptLibrarySortMode.recentlyUpdated => l10n.librarySortRecentlyUpdated,
      PromptLibrarySortMode.favoriteFirst => l10n.librarySortFavoriteFirst,
      PromptLibrarySortMode.titleAsc => l10n.librarySortTitleAsc,
      PromptLibrarySortMode.titleDesc => l10n.librarySortTitleDesc,
      PromptLibrarySortMode.category => l10n.librarySortCategory,
    };
  }

  IconData _sortModeIcon(PromptLibrarySortMode mode) {
    return switch (mode) {
      PromptLibrarySortMode.newest => Icons.schedule_rounded,
      PromptLibrarySortMode.oldest => Icons.history_rounded,
      PromptLibrarySortMode.recentlyUpdated => Icons.update_rounded,
      PromptLibrarySortMode.favoriteFirst => Icons.star_outline_rounded,
      PromptLibrarySortMode.titleAsc => Icons.sort_by_alpha_rounded,
      PromptLibrarySortMode.titleDesc => Icons.sort_by_alpha_rounded,
      PromptLibrarySortMode.category => Icons.category_outlined,
    };
  }

  void _selectSortMode(PromptLibrarySortMode mode) {
    widget.viewModel.library.setSortMode(mode);
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  /// 词库排序选择器（宽屏下拉选择器，窄屏紧凑图标按钮弹出菜单）
  Widget _buildSortControl(BuildContext context, {required bool compact}) {
    if (_isInboxSelected) return const SizedBox.shrink();
    final l10n = context.l10n;
    final current = widget.viewModel.library.sortMode;

    if (compact) {
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Builder(
          builder: (btnContext) {
            return AppIconButton(
              key: const Key('library_sort_button'),
              icon: Icons.swap_vert_rounded,
              size: 34,
              iconSize: 18,
              variant: current != PromptLibrarySortMode.newest
                  ? AppIconButtonVariant.primary
                  : AppIconButtonVariant.outlined,
              tooltip:
                  '${l10n.librarySortTooltip}：${_sortModeLabel(context, current)}',
              onPressed: () {
                final renderObj = btnContext.findRenderObject();
                if (renderObj is! RenderBox) return;
                final pos = renderObj.localToGlobal(
                  Offset(0, renderObj.size.height + 6),
                );
                showStudioContextMenu(
                  btnContext,
                  position: pos,
                  actions: [
                    for (final mode in PromptLibrarySortMode.values)
                      ContextMenuItem(
                        icon: mode == current
                            ? Icons.check_rounded
                            : _sortModeIcon(mode),
                        label: _sortModeLabel(context, mode),
                        onTap: () => _selectSortMode(mode),
                      ),
                  ],
                );
              },
            );
          },
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Tooltip(
        message: l10n.librarySortTooltip,
        child: SizedBox(
          height: 34,
          child: AppDropdown<PromptLibrarySortMode>(
            key: const Key('library_sort_dropdown'),
            value: current,
            variant: AppDropdownVariant.compact,
            isExpanded: false,
            searchable: false,
            menuWidth: 168,
            items: [
              for (final mode in PromptLibrarySortMode.values)
                AppDropdownItem<PromptLibrarySortMode>(
                  value: mode,
                  icon: _sortModeIcon(mode),
                  label: _sortModeLabel(context, mode),
                ),
            ],
            onChanged: _selectSortMode,
          ),
        ),
      ),
    );
  }

  /// 按系列收纳开关按钮
  Widget _buildGroupSeriesToggleButton(
    BuildContext context, {
    required bool compact,
  }) {
    if (_isInboxSelected) return const SizedBox.shrink();
    final l10n = context.l10n;
    final active = _groupBySeries && _activeSeriesFilter == null;
    return Padding(
      padding: EdgeInsets.only(right: compact ? 6 : 8),
      child: AppIconButton(
        key: const Key('library_group_series_toggle_button'),
        icon: Icons.layers_outlined,
        size: 34,
        iconSize: 17,
        variant: active
            ? AppIconButtonVariant.primary
            : AppIconButtonVariant.outlined,
        tooltip: l10n.libraryGroupBySeriesTooltip,
        onPressed: () {
          _mutateState(() {
            if (_activeSeriesFilter != null) {
              _activeSeriesFilter = null;
              _groupBySeries = true;
            } else {
              _groupBySeries = !_groupBySeries;
            }
          });
        },
      ),
    );
  }

  Widget _buildOrganizerStatusOrLogs(BuildContext context) {
    return _PromptLibraryOrganizerStatusSection(
      viewModel: widget.viewModel,
      showOrganizerLogs: _showOrganizerLogs,
      onOpenLogs: () => _mutateState(() => _showOrganizerLogs = true),
      onCloseLogs: () => _mutateState(() => _showOrganizerLogs = false),
    );
  }
}

/// 词库画廊顶栏 (支持移动端紧凑单行、窄屏双行与宽屏单行布局)
class _PromptLibraryHeaderBar extends StatelessWidget {
  final int totalCount;
  final bool compact;
  final TextEditingController searchController;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback? onExpandSidebar;
  final Widget? Function(BuildContext context, bool compact) buildCloseButton;
  final List<Widget> Function(BuildContext context, bool compact) buildActions;

  const _PromptLibraryHeaderBar({
    required this.totalCount,
    required this.compact,
    required this.searchController,
    required this.onSearchChanged,
    required this.onExpandSidebar,
    required this.buildCloseButton,
    required this.buildActions,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final searchField = AppSearchField(
          controller: searchController,
          hintText: l10n.librarySearchHint,
          debounceDuration: const Duration(milliseconds: 150),
          onChanged: onSearchChanged,
          onClear: () => onSearchChanged(''),
        );

        if (compact) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
              children: [
                if (onExpandSidebar != null) ...[
                  AppIconButton(
                    key: const Key('library_expand_sidebar_button'),
                    icon: Icons.keyboard_double_arrow_right_rounded,
                    size: 30,
                    iconSize: 17,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.sidebarExpandTooltip,
                    onPressed: onExpandSidebar,
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(child: SizedBox(height: 34, child: searchField)),
                const SizedBox(width: 6),
                ...buildActions(context, true),
              ],
            ),
          );
        }

        final title = _PromptLibraryTitleBadge(
          totalCount: totalCount,
          onExpandSidebar: onExpandSidebar,
          closeButton: buildCloseButton(context, isNarrow),
        );

        if (isNarrow) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: title),
                    ...buildActions(context, true),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(height: 34, child: searchField),
              ],
            ),
          );
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(
            onExpandSidebar != null ? 12 : 20,
            14,
            20,
            8,
          ),
          child: Row(
            children: [
              Expanded(child: title),
              const SizedBox(width: 16),
              Expanded(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 280),
                  child: SizedBox(height: 34, child: searchField),
                ),
              ),
              const SizedBox(width: 10),
              ...buildActions(context, false),
            ],
          ),
        );
      },
    );
  }
}

/// 词库顶栏标题徽章 (展开侧边栏按钮 + 返回按钮 + 图标 + 标题 + 计数)
class _PromptLibraryTitleBadge extends StatelessWidget {
  final int totalCount;
  final VoidCallback? onExpandSidebar;
  final Widget? closeButton;

  const _PromptLibraryTitleBadge({
    required this.totalCount,
    required this.onExpandSidebar,
    required this.closeButton,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onExpandSidebar != null) ...[
          AppIconButton(
            key: const Key('library_expand_sidebar_button'),
            icon: Icons.keyboard_double_arrow_right_rounded,
            size: 30,
            iconSize: 17,
            variant: AppIconButtonVariant.ghost,
            tooltip: l10n.sidebarExpandTooltip,
            onPressed: onExpandSidebar,
          ),
          const SizedBox(width: 2),
        ],
        if (closeButton != null) ...[closeButton!, const SizedBox(width: 4)],
        Icon(
          Icons.collections_bookmark_outlined,
          size: 18,
          color: colors.primary,
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            l10n.tabLibrary,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '$totalCount',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.textMuted,
          ),
        ),
      ],
    );
  }
}

/// 词库内联分类分段筛选条
class _PromptLibraryCategoryBar extends StatelessWidget {
  final List<String> categories;
  final Map<String, int> counts;
  final int inboxCount;
  final String selectedCategory;
  final IconData Function(String cat) getCategoryIcon;
  final ValueChanged<String> onCategoryChanged;

  const _PromptLibraryCategoryBar({
    required this.categories,
    required this.counts,
    required this.inboxCount,
    required this.selectedCategory,
    required this.getCategoryIcon,
    required this.onCategoryChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return Padding(
          padding: isNarrow
              ? const EdgeInsets.fromLTRB(10, 0, 10, 6)
              : const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: AppSegmentedPillBar<String>(
            scrollable: true,
            variant: AppPillVariant.soft,
            spacing: isNarrow ? 4.0 : 6.0,
            itemPadding: isNarrow
                ? const EdgeInsets.symmetric(horizontal: 8, vertical: 4)
                : const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            selectedValue: selectedCategory,
            onValueChanged: onCategoryChanged,
            items: [
              if (categories.isNotEmpty)
                AppSegmentedItem<String>(
                  value: categories.first,
                  label: comboCategoryLabelOf(l10n, categories.first),
                  tooltip: comboCategoryLabelOf(l10n, categories.first),
                  icon: getCategoryIcon(categories.first),
                  badgeLabel: '${counts[categories.first] ?? 0}',
                ),
              AppSegmentedItem<String>(
                value: _PromptLibraryViewState._inboxCategorySentinel,
                label: l10n.libraryCategoryInbox,
                tooltip: l10n.libraryCategoryInbox,
                icon: Icons.inbox_outlined,
                activeColor: colors.warning,
                badgeLabel: '$inboxCount',
              ),
              for (final cat in categories.skip(1))
                AppSegmentedItem<String>(
                  value: cat,
                  label: comboCategoryLabelOf(l10n, cat),
                  tooltip: comboCategoryLabelOf(l10n, cat),
                  icon: getCategoryIcon(cat),
                  activeColor: PromptComboEntry.isCharacterCategory(cat)
                      ? colors.error
                      : null,
                  badgeLabel: '${counts[cat] ?? 0}',
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 进入某系列钻取后的顶部面包屑与快捷操作条
class _PromptLibraryActiveSeriesBanner extends StatelessWidget {
  final String seriesName;
  final int memberCount;
  final VoidCallback onClearSeries;
  final VoidCallback onSendToAgent;
  final VoidCallback onManageMembers;
  final VoidCallback onRename;
  final VoidCallback onDissolve;

  const _PromptLibraryActiveSeriesBanner({
    required this.seriesName,
    required this.memberCount,
    required this.onClearSeries,
    required this.onSendToAgent,
    required this.onManageMembers,
    required this.onRename,
    required this.onDissolve,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return Container(
          margin: isNarrow
              ? const EdgeInsets.fromLTRB(10, 0, 10, 8)
              : const EdgeInsets.fromLTRB(20, 0, 20, 10),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.primary.withValues(alpha: 0.25)),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              _buildSeriesTitleRow(context),
              _buildSeriesActionsRow(context),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSeriesTitleRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppActionButton(
          icon: Icons.arrow_back_rounded,
          iconSize: 14,
          label: l10n.librarySeriesAllBack,
          variant: AppActionButtonVariant.ghost,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          onPressed: onClearSeries,
        ),
        const SizedBox(width: 4),
        Icon(Icons.layers_outlined, size: 15, color: colors.primary),
        const SizedBox(width: 5),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: Text(
            seriesName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          l10n.librarySeriesCountBadge(memberCount),
          style: TextStyle(fontSize: 11.5, color: colors.textMuted),
        ),
      ],
    );
  }

  Widget _buildSeriesActionsRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        AppActionButton(
          icon: Icons.chat_bubble_outline_rounded,
          iconSize: 14,
          label: l10n.libraryMenuSendToAgent,
          variant: AppActionButtonVariant.outlined,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          onPressed: onSendToAgent,
        ),
        AppActionButton(
          icon: Icons.playlist_add_rounded,
          iconSize: 15,
          label: l10n.librarySeriesAddMembers,
          variant: AppActionButtonVariant.outlined,
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          onPressed: onManageMembers,
        ),
        AppIconButton(
          icon: Icons.drive_file_rename_outline_rounded,
          size: 28,
          iconSize: 15,
          variant: AppIconButtonVariant.ghost,
          tooltip: l10n.libraryMenuRenameSeries,
          onPressed: onRename,
        ),
        AppIconButton(
          icon: Icons.link_off_rounded,
          size: 28,
          iconSize: 15,
          iconColor: colors.error,
          variant: AppIconButtonVariant.ghost,
          tooltip: l10n.libraryMenuDissolveSeries,
          onPressed: onDissolve,
        ),
      ],
    );
  }
}

/// 整理助手运行状态横幅与日志折叠面板
class _PromptLibraryOrganizerStatusSection extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool showOrganizerLogs;
  final VoidCallback onOpenLogs;
  final VoidCallback onCloseLogs;

  const _PromptLibraryOrganizerStatusSection({
    required this.viewModel,
    required this.showOrganizerLogs,
    required this.onOpenLogs,
    required this.onCloseLogs,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final showRunningBanner =
            !showOrganizerLogs && viewModel.inboxOrganizer.isOrganizing;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppPanelReveal(
              visible: showRunningBanner,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              maintainState: false,
              child: _buildRunningBanner(context),
            ),
            AppPanelReveal(
              visible: showOrganizerLogs,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              maintainState: false,
              child: PromptInboxOrganizerLogPanel(
                viewModel: viewModel,
                onClose: onCloseLogs,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildRunningBanner(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 14,
            height: 14,
            child: Center(
              child: AppMatrixDotLoader(
                variant: AppMatrixDotVariant.orbit,
                rounded: true,
                dotSize: 1.9,
                gap: 1.4,
                baseColor: colors.primary.withValues(alpha: 0.25),
                activeColor: colors.primary,
              ),
            ),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: AppShimmerText(
              text:
                  viewModel.inboxOrganizer.status ??
                  l10n.libraryInboxRunningBanner,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              baseColor: colors.textSecondary,
              highlightColor: colors.textPrimary,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          AppActionButton(
            icon: Icons.notes_rounded,
            label: l10n.libraryInboxViewLogs,
            variant: AppActionButtonVariant.ghost,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            onPressed: onOpenLogs,
          ),
          const SizedBox(width: 4),
          AppActionButton(
            icon: Icons.stop_rounded,
            label: l10n.libraryInboxStopOrganizing,
            variant: AppActionButtonVariant.danger,
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            onPressed: viewModel.inboxOrganizer.abort,
          ),
        ],
      ),
    );
  }
}
