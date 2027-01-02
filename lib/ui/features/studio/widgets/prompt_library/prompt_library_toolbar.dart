part of '../prompt_library_view.dart';

/// 词库画廊顶栏、分类导航、系列筛选横幅与整理工具栏分部
extension _PromptLibraryToolbar on _PromptLibraryViewState {
  Widget _buildHeader(BuildContext context, int totalCount) {
    final colors = context.colors;
    final l10n = context.l10n;

    return StudioTourAnchor(
      id: StudioTourAnchorId.libraryHeader,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 820;

          final title = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onExpandSidebar != null) ...[
                AppIconButton(
                  key: const Key('library_expand_sidebar_button'),
                  icon: Icons.keyboard_double_arrow_right_rounded,
                  size: 30,
                  iconSize: 17,
                  variant: AppIconButtonVariant.ghost,
                  tooltip: l10n.sidebarExpandTooltip,
                  onPressed: widget.onExpandSidebar,
                ),
                const SizedBox(width: AppSpacing.xxs),
              ],
              if (widget.onClose != null) ...[
                _buildCloseButton(context, compact: isNarrow),
                const SizedBox(width: AppSpacing.xs),
              ],
              Icon(
                Icons.collections_bookmark_outlined,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: AppSpacing.sm),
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
              const SizedBox(width: AppSpacing.sm),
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

          final searchField = AppSearchField(
            controller: _searchController,
            hintText: l10n.librarySearchHint,
            debounceDuration: AppMotionDurations.searchDebounce,
            onChanged: _applySearchQuery,
            onClear: () => _applySearchQuery(''),
          );

          // 移动端紧凑模式：返回键、药丸搜索框与操作入口融合进单行，紧接分类胶囊栏，彻底释放纵向空间。
          if (widget.compact) {
            final isCompactNarrow = constraints.maxWidth < 520;
            final compactSearchField = AppSearchField(
              controller: _searchController,
              hintText: l10n.librarySearchHint,
              height: 36,
              radius: AppRadius.pill,
              debounceDuration: AppMotionDurations.searchDebounce,
              onChanged: _applySearchQuery,
              onClear: () => _applySearchQuery(''),
            );
            final leadingAction = widget.onClose != null
                ? AppIconButton(
                    key: const Key('mobile_library_back_button'),
                    icon: Icons.arrow_back_rounded,
                    size: 36,
                    iconSize: 18,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.floating,
                    tooltip: l10n.close,
                    onPressed: widget.onClose,
                  )
                : widget.onExpandSidebar != null
                ? AppIconButton(
                    key: const Key('library_expand_sidebar_button'),
                    icon: Icons.keyboard_double_arrow_right_rounded,
                    size: 30,
                    iconSize: 17,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.sidebarExpandTooltip,
                    onPressed: widget.onExpandSidebar,
                  )
                : null;

            if (isCompactNarrow) {
              return Padding(
                key: const ValueKey('mobile_library_header'),
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.smMd,
                  AppSpacing.xsSm,
                  AppSpacing.smMd,
                  AppSpacing.xsSm,
                ),
                child: Row(
                  children: [
                    if (leadingAction != null) ...[
                      leadingAction,
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Expanded(child: compactSearchField),
                    const SizedBox(width: AppSpacing.sm),
                    _buildCompactToolsButton(context),
                    const SizedBox(width: AppSpacing.xsSm),
                    _buildNewComboButton(context, compact: true, pill: true),
                  ],
                ),
              );
            }

            return Padding(
              key: const ValueKey('mobile_library_header'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.smMd,
                AppSpacing.xsSm,
                AppSpacing.smMd,
                AppSpacing.xsSm,
              ),
              child: Row(
                children: [
                  if (leadingAction != null) ...[
                    leadingAction,
                    const SizedBox(width: AppSpacing.sm),
                  ],
                  Expanded(child: compactSearchField),
                  const SizedBox(width: AppSpacing.sm),
                  _buildSortControl(context, compact: true),
                  _buildGroupSeriesToggleButton(context, compact: true),
                  _buildOrganizerLogToggleButton(context, compact: true),
                  _buildSyncButton(context, compact: true),
                  const SizedBox(width: AppSpacing.xsSm),
                  _buildManageMenu(context, compact: true),
                  const SizedBox(width: AppSpacing.xsSm),
                  _buildNewComboButton(context, compact: true, pill: true),
                ],
              ),
            );
          }

          if (isNarrow) {
            final isVeryNarrow = constraints.maxWidth < 520;
            return Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.smMd,
                AppSpacing.smMd,
                AppSpacing.smMd,
                AppSpacing.xsSm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: title),
                      if (isVeryNarrow) ...[
                        _buildCompactToolsButton(context),
                        const SizedBox(width: AppSpacing.xsSm),
                        _buildNewComboButton(context, compact: true),
                      ] else ...[
                        _buildSortControl(context, compact: true),
                        _buildGroupSeriesToggleButton(context, compact: true),
                        _buildOrganizerLogToggleButton(context, compact: true),
                        _buildSyncButton(context, compact: true),
                        const SizedBox(width: AppSpacing.xsSm),
                        _buildManageMenu(context, compact: true),
                        const SizedBox(width: AppSpacing.xsSm),
                        _buildNewComboButton(context, compact: true),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  SizedBox(height: 34, child: searchField),
                ],
              ),
            );
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              widget.onExpandSidebar != null ? 12 : AppSpacing.xl,
              AppSpacing.mdLg,
              AppSpacing.xl,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: AppSpacing.lg),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 280),
                    child: SizedBox(height: 34, child: searchField),
                  ),
                ),
                const SizedBox(width: AppSpacing.smMd),
                _buildSortControl(context, compact: false),
                _buildGroupSeriesToggleButton(context, compact: false),
                _buildOrganizerLogToggleButton(context, compact: false),
                _buildSyncButton(context, compact: false),
                const SizedBox(width: AppSpacing.sm),
                _buildManageMenu(context, compact: false),
                const SizedBox(width: AppSpacing.sm),
                _buildNewComboButton(context, compact: false),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCategoryBar(
    BuildContext context,
    List<String> categories,
    Map<String, int> counts, {
    required int inboxCount,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? AppSpacing.smMd : AppSpacing.xl;
        return Padding(
          // 横向留白移入 scrollPadding 以实现全出血滚动并完整展现首尾阴影；
          // 底部预留 10px 容纳立体档阴影，避免被下方画廊顶缘渐隐遮罩覆盖。
          padding: const EdgeInsets.only(bottom: AppSpacing.smMd),
          child: AppSegmentedPillBar<String>(
            scrollable: true,
            scrollPadding: EdgeInsets.symmetric(horizontal: hPad),
            variant: AppPillVariant.soft,
            spacing: isNarrow ? 4.0 : 6.0,
            itemPadding: isNarrow
                ? const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  )
                : const EdgeInsets.symmetric(
                    horizontal: AppSpacing.smMd,
                    vertical: AppSpacing.xsSm,
                  ),
            selectedValue: _selectedCategory,
            onValueChanged: (cat) {
              _mutateState(() {
                _selectedCategory = cat;
                if (cat == PromptComboCategories.inboxSentinel) {
                  _activeSeriesFilter = null;
                }
              });
              if (_gridScrollController.hasClients) {
                _gridScrollController.jumpTo(0);
              }
            },
            items: [
              if (categories.isNotEmpty)
                AppSegmentedItem<String>(
                  value: categories.first,
                  label: comboCategoryLabelOf(l10n, categories.first),
                  tooltip: comboCategoryLabelOf(l10n, categories.first),
                  icon: _getCategoryIcon(categories.first),
                  badgeLabel: '${counts[categories.first] ?? 0}',
                ),
              AppSegmentedItem<String>(
                value: PromptComboCategories.inboxSentinel,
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
                  icon: _getCategoryIcon(cat),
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

  /// 进入某系列钻取后的顶部面包屑与快捷操作条
  Widget _buildActiveSeriesBanner(
    BuildContext context,
    String seriesName,
    int memberCount,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        return AppSoftContainer(
          margin: isNarrow
              ? const EdgeInsets.fromLTRB(
                  AppSpacing.smMd,
                  0,
                  AppSpacing.smMd,
                  AppSpacing.sm,
                )
              : const EdgeInsets.fromLTRB(
                  AppSpacing.xl,
                  0,
                  AppSpacing.xl,
                  AppSpacing.smMd,
                ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smMd,
            vertical: AppSpacing.xsSm,
          ),
          radius: AppRadius.md,
          child: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppActionButton(
                    icon: Icons.arrow_back_rounded,
                    iconSize: 14,
                    label: l10n.commonAll,
                    variant: AppActionButtonVariant.ghost,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    onPressed: () {
                      _mutateState(() => _activeSeriesFilter = null);
                      if (_gridScrollController.hasClients) {
                        _gridScrollController.jumpTo(0);
                      }
                    },
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Icon(Icons.layers_outlined, size: 15, color: colors.primary),
                  const SizedBox(width: AppSpacing.xsSm),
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
                  const SizedBox(width: AppSpacing.xsSm),
                  Text(
                    l10n.librarySeriesCountBadge(memberCount),
                    style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  AppActionButton(
                    icon: Icons.chat_bubble_outline_rounded,
                    iconSize: 14,
                    label: l10n.libraryMenuSendToAgent,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    onPressed: () => _sendSeriesToAgent(seriesName),
                  ),
                  AppActionButton(
                    icon: Icons.playlist_add_rounded,
                    iconSize: 15,
                    label: l10n.librarySeriesAddMembers,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    onPressed: () =>
                        _manageSeriesMembers(initialSeriesName: seriesName),
                  ),
                  AppIconButton(
                    icon: Icons.drive_file_rename_outline_rounded,
                    size: 28,
                    iconSize: 15,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.libraryMenuRenameSeries,
                    onPressed: () => _renameSeries(seriesName),
                  ),
                  AppIconButton(
                    icon: Icons.link_off_rounded,
                    size: 28,
                    iconSize: 15,
                    iconColor: colors.error,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.libraryMenuDissolveSeries,
                    onPressed: () => _confirmDissolveSeries(seriesName),
                  ),
                ],
              ),
            ],
          ),
        );
      },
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
    unawaited(widget.viewModel.library.setSortMode(mode));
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
        padding: const EdgeInsets.only(right: AppSpacing.xsSm),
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
                showAppContextMenu(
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
      padding: const EdgeInsets.only(right: AppSpacing.sm),
      child: AppTooltip(
        triggerMode: TooltipTriggerMode.longPress,
        message: l10n.librarySortTooltip,
        child: SizedBox(
          height: 34,
          child: AppDropdown<PromptLibrarySortMode>(
            key: const Key('library_sort_dropdown'),
            value: current,
            variant: AppDropdownVariant.compact,
            isExpanded: false,
            searchable: false,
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
    final vm = widget.viewModel;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: vm.inboxOrganizerStatusNotifier,
          builder: (context, _) {
            final colors = context.colors;
            final l10n = context.l10n;
            final showRunningBanner =
                !_showOrganizerLogs && vm.inboxOrganizer.isOrganizing;
            return AppPanelReveal(
              visible: showRunningBanner,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              enableBlur: false,
              maintainState: false,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 600;
                  final hMargin = isNarrow ? AppSpacing.smMd : AppSpacing.xl;
                  final statusRow = Row(
                    children: [
                      const AppMatrixDotLoader.inlineOrbit(),
                      const SizedBox(width: AppSpacing.smMd),
                      Expanded(
                        child: AppShimmerText(
                          text:
                              vm.inboxOrganizer.status ??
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
                    ],
                  );
                  final viewLogsButton = AppActionButton(
                    icon: Icons.notes_rounded,
                    label: l10n.libraryInboxViewLogs,
                    variant: AppActionButtonVariant.ghost,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    onPressed: () =>
                        _mutateState(() => _showOrganizerLogs = true),
                  );
                  final stopButton = AppActionButton(
                    icon: Icons.stop_rounded,
                    label: l10n.libraryInboxStopOrganizing,
                    variant: AppActionButtonVariant.danger,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xs,
                    ),
                    onPressed: vm.inboxOrganizer.abort,
                  );

                  return AppSoftContainer(
                    margin: EdgeInsets.fromLTRB(
                      hMargin,
                      0,
                      hMargin,
                      AppSpacing.smMd,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: isNarrow
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              statusRow,
                              const SizedBox(height: AppSpacing.xsSm),
                              Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                alignment: WrapAlignment.end,
                                children: [viewLogsButton, stopButton],
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(child: statusRow),
                              const SizedBox(width: AppSpacing.sm),
                              viewLogsButton,
                              const SizedBox(width: AppSpacing.xs),
                              stopButton,
                            ],
                          ),
                  );
                },
              ),
            );
          },
        ),
        AppPanelReveal(
          visible: _showOrganizerLogs,
          openDuration: AppMotionDurations.fast,
          closeDuration: AppMotionDurations.quick,
          slideOffset: AppMotionDistances.base,
          enableBlur: false,
          maintainState: false,
          child: PromptInboxOrganizerLogPanel(
            viewModel: vm,
            onClose: () => _mutateState(() => _showOrganizerLogs = false),
          ),
        ),
      ],
    );
  }
}
