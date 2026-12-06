part of '../prompt_library_view.dart';

/// 词库画廊顶栏、分类导航、系列筛选横幅与整理工具栏分部
extension _PromptLibraryToolbar on _PromptLibraryViewState {
  Widget _buildHeader(BuildContext context, int totalCount) {
    final colors = context.colors;
    final l10n = context.l10n;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;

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
              const SizedBox(width: 2),
            ],
            if (widget.onClose != null) ...[
              _buildCloseButton(context, compact: isNarrow),
              const SizedBox(width: 4),
            ],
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

        final searchField = AppSearchField(
          controller: _searchController,
          hintText: l10n.librarySearchHint,
          debounceDuration: const Duration(milliseconds: 150),
          onChanged: (val) {
            final q = val.trim();
            if (q != _searchQuery) {
              _mutateState(() => _searchQuery = q);
            }
          },
          onClear: () {
            _mutateState(() => _searchQuery = '');
          },
        );

        // 移动端紧凑壳层：顶部栏已展示「词库」标题，此处合并为单行搜索+操作条释放纵向空间
        if (widget.compact) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
            child: Row(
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
                  const SizedBox(width: 4),
                ],
                Expanded(child: SizedBox(height: 34, child: searchField)),
                const SizedBox(width: 6),
                _buildSortControl(context, compact: true),
                _buildGroupSeriesToggleButton(context, compact: true),
                _buildOrganizerLogToggleButton(context, compact: true),
                _buildSyncButton(context, compact: true),
                const SizedBox(width: 6),
                _buildManageMenu(context, compact: true),
                const SizedBox(width: 6),
                _buildNewComboButton(context, compact: true),
              ],
            ),
          );
        }

        if (isNarrow) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: title),
                    _buildSortControl(context, compact: true),
                    _buildGroupSeriesToggleButton(context, compact: true),
                    _buildOrganizerLogToggleButton(context, compact: true),
                    _buildSyncButton(context, compact: true),
                    const SizedBox(width: 6),
                    _buildManageMenu(context, compact: true),
                    const SizedBox(width: 6),
                    _buildNewComboButton(context, compact: true),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(height: 34, child: searchField),
              ],
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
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
              _buildSortControl(context, compact: false),
              _buildGroupSeriesToggleButton(context, compact: false),
              _buildOrganizerLogToggleButton(context, compact: false),
              _buildSyncButton(context, compact: false),
              const SizedBox(width: 8),
              _buildManageMenu(context, compact: false),
              const SizedBox(width: 8),
              _buildNewComboButton(context, compact: false),
            ],
          ),
        );
      },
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
            selectedValue: _selectedCategory,
            onValueChanged: (cat) {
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
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppActionButton(
                    icon: Icons.arrow_back_rounded,
                    iconSize: 14,
                    label: l10n.librarySeriesAllBack,
                    variant: AppActionButtonVariant.ghost,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onPressed: () {
                      _mutateState(() => _activeSeriesFilter = null);
                      if (_gridScrollController.hasClients) {
                        _gridScrollController.jumpTo(0);
                      }
                    },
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
                      horizontal: 9,
                      vertical: 4,
                    ),
                    onPressed: () => _sendSeriesToAgent(seriesName),
                  ),
                  AppActionButton(
                    icon: Icons.playlist_add_rounded,
                    iconSize: 15,
                    label: l10n.librarySeriesAddMembers,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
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
    widget.viewModel.setPromptLibrarySortMode(mode);
    if (_gridScrollController.hasClients) {
      _gridScrollController.jumpTo(0);
    }
  }

  /// 词库排序选择器（宽屏下拉选择器，窄屏紧凑图标按钮弹出菜单）
  Widget _buildSortControl(BuildContext context, {required bool compact}) {
    if (_isInboxSelected) return const SizedBox.shrink();
    final l10n = context.l10n;
    final current = widget.viewModel.promptLibrarySortMode;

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
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final colors = context.colors;
        final l10n = context.l10n;
        if (_showOrganizerLogs) {
          return PromptInboxOrganizerLogPanel(
            viewModel: vm,
            onClose: () => _mutateState(() => _showOrganizerLogs = false),
          );
        }
        if (!vm.isOrganizingInbox) {
          return const SizedBox.shrink();
        }
        return Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 10),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: colors.primaryTint.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.primary.withValues(alpha: 0.35)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 13,
                height: 13,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  vm.inboxOrganizerStatus ?? l10n.libraryInboxRunningBanner,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AppActionButton(
                icon: Icons.terminal_rounded,
                label: l10n.libraryInboxViewLogs,
                variant: AppActionButtonVariant.outlined,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                onPressed: () => _mutateState(() => _showOrganizerLogs = true),
              ),
              const SizedBox(width: 6),
              AppActionButton(
                icon: Icons.stop_rounded,
                label: l10n.libraryInboxStopOrganizing,
                variant: AppActionButtonVariant.danger,
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                onPressed: () => vm.abortInboxOrganizer(),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildInboxToolbar(BuildContext context, int inboxCount) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.isOrganizingInbox;
        final hasLogs = vm.hasInboxOrganizerLogs;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 600;
            return Padding(
              padding: isNarrow
                  ? const EdgeInsets.fromLTRB(10, 0, 10, 8)
                  : const EdgeInsets.fromLTRB(20, 0, 20, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (running)
                    AppActionButton(
                      key: const Key('library_inbox_stop_button'),
                      icon: Icons.stop_rounded,
                      iconSize: 15,
                      label: l10n.libraryInboxStopOrganizing,
                      variant: AppActionButtonVariant.danger,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      onPressed: () => vm.abortInboxOrganizer(),
                    )
                  else
                    AppActionButton(
                      key: const Key('library_inbox_organize_all_button'),
                      icon: Icons.auto_awesome_outlined,
                      iconSize: 15,
                      label: l10n.libraryInboxAskAgentAll,
                      variant: AppActionButtonVariant.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      onPressed: inboxCount > 0
                          ? () => _askAgentToOrganizeInbox()
                          : null,
                    ),
                  AppActionButton(
                    key: const Key('library_inbox_organizer_settings_button'),
                    icon: Icons.tune_rounded,
                    iconSize: 15,
                    label: l10n.libraryInboxOrganizerSettings,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    onPressed: () => PromptInboxOrganizerSettingsDialog.show(
                      context,
                      viewModel: vm,
                    ),
                  ),
                  if (hasLogs || running)
                    AppActionButton(
                      key: const Key('library_inbox_toggle_logs_button'),
                      icon: Icons.terminal_rounded,
                      iconSize: 15,
                      label: _showOrganizerLogs
                          ? l10n.libraryInboxHideLogs
                          : l10n.libraryInboxViewLogs,
                      variant: AppActionButtonVariant.outlined,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      onPressed: () => _mutateState(
                        () => _showOrganizerLogs = !_showOrganizerLogs,
                      ),
                    ),
                  if (inboxCount > 0)
                    AppActionButton(
                      key: const Key('library_inbox_clear_all_button'),
                      icon: Icons.delete_sweep_outlined,
                      iconSize: 15,
                      label: l10n.libraryInboxClearAll,
                      variant: AppActionButtonVariant.ghost,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      onPressed: running
                          ? null
                          : () => _confirmClearInbox(inboxCount),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 顶部全局整理日志开关（任意分类页均可收起或重开日志栏，不必切回待整理区）
  Widget _buildOrganizerLogToggleButton(
    BuildContext context, {
    required bool compact,
  }) {
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.isOrganizingInbox;
        final hasLogs = vm.hasInboxOrganizerLogs;
        if (!running && !hasLogs && !_showOrganizerLogs) {
          return const SizedBox.shrink();
        }
        final l10n = context.l10n;
        final label = _showOrganizerLogs
            ? l10n.libraryInboxHideLogs
            : l10n.libraryInboxViewLogs;

        if (compact) {
          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: AppIconButton(
              key: const Key('library_header_toggle_logs_button'),
              icon: _showOrganizerLogs
                  ? Icons.expand_less_rounded
                  : Icons.terminal_rounded,
              size: 34,
              iconSize: 17,
              variant: _showOrganizerLogs
                  ? AppIconButtonVariant.primary
                  : AppIconButtonVariant.outlined,
              tooltip: label,
              onPressed: () =>
                  _mutateState(() => _showOrganizerLogs = !_showOrganizerLogs),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: SizedBox(
            height: 34,
            child: AppActionButton(
              key: const Key('library_header_toggle_logs_button'),
              icon: _showOrganizerLogs
                  ? Icons.expand_less_rounded
                  : Icons.terminal_rounded,
              iconSize: 15,
              label: label,
              variant: AppActionButtonVariant.outlined,
              isLoading: running && !_showOrganizerLogs,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 0),
              onPressed: () =>
                  _mutateState(() => _showOrganizerLogs = !_showOrganizerLogs),
            ),
          ),
        );
      },
    );
  }

  /// 快捷云同步按钮 (已配置则触发双向合并，未配置则打开设置弹窗)
  Widget _buildSyncButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    final vm = widget.viewModel;
    final syncing = vm.isSyncingPromptLibrary;
    final stage = vm.promptSyncStage;
    final autoOn =
        vm.isPromptAutoSyncEnabled && vm.promptLibrarySyncConfig.isConfigured;
    final syncErr = vm.lastPromptSyncError;
    final tooltip = syncing
        ? (stage ?? l10n.librarySyncingLabel)
        : syncErr != null
        ? l10n.librarySyncFailed(syncErr)
        : autoOn
        ? '${l10n.librarySyncButton} (${l10n.librarySyncAutoBadge})'
        : l10n.librarySyncButton;

    if (compact) {
      return AppIconButton(
        key: const Key('library_cloud_sync_button'),
        icon: syncing ? Icons.sync_rounded : Icons.cloud_sync_outlined,
        size: 34,
        iconSize: 17,
        variant: AppIconButtonVariant.outlined,
        tooltip: tooltip,
        onPressed: syncing
            ? null
            : () => _handleSync(PromptLibrarySyncMode.merge),
      );
    }

    return Tooltip(
      message: tooltip,
      child: SizedBox(
        height: 34,
        child: AppActionButton(
          key: const Key('library_cloud_sync_button'),
          icon: Icons.cloud_sync_outlined,
          iconSize: 15,
          label: syncing ? l10n.librarySyncingLabel : l10n.librarySyncButton,
          variant: AppActionButtonVariant.outlined,
          isLoading: syncing,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
          onPressed: syncing
              ? null
              : () => _handleSync(PromptLibrarySyncMode.merge),
        ),
      ),
    );
  }

  /// 统一 Notion 风格管理弹出菜单 (导出 / 导入 / 云同步设置与恢复)
  Widget _buildManageMenu(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;

    void openMenu(BuildContext btnContext) {
      final renderObj = btnContext.findRenderObject();
      if (renderObj is! RenderBox) return;
      final bottomLeft = renderObj.localToGlobal(
        Offset(0, renderObj.size.height + 6),
      );
      showStudioContextMenu(
        btnContext,
        position: bottomLeft,
        actions: [
          ContextMenuItem(
            icon: Icons.layers_outlined,
            label: l10n.libraryMenuCreateSeries,
            onTap: () => _manageSeriesMembers(
              initialSeriesName: _activeSeriesFilter ?? '',
            ),
          ),
          const ContextMenuDivider(),
          ContextMenuItem(
            icon: Icons.tune_outlined,
            label: l10n.librarySyncSettingsMenu,
            onTap: () => PromptLibrarySyncDialog.show(
              context,
              viewModel: widget.viewModel,
            ),
          ),
          const ContextMenuDivider(),
          ContextMenuItem(
            icon: Icons.file_download_outlined,
            label: l10n.libraryExportJson,
            onTap: _handleExport,
          ),
          ContextMenuItem(
            icon: Icons.file_upload_outlined,
            label: l10n.libraryImportJson,
            onTap: _handleImport,
          ),
        ],
      );
    }

    return Builder(
      builder: (btnContext) {
        if (compact) {
          return AppIconButton(
            key: const Key('library_manage_menu_button'),
            icon: Icons.more_horiz_rounded,
            size: 34,
            iconSize: 18,
            variant: AppIconButtonVariant.outlined,
            tooltip: l10n.libraryDataManagement,
            onPressed: () => openMenu(btnContext),
          );
        }
        return Tooltip(
          message: l10n.libraryDataManagement,
          child: SizedBox(
            height: 34,
            child: AppActionButton(
              key: const Key('library_manage_menu_button'),
              icon: Icons.more_horiz_rounded,
              iconSize: 16,
              label: l10n.libraryManageButton,
              variant: AppActionButtonVariant.outlined,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 0),
              onPressed: () => openMenu(btnContext),
            ),
          ),
        );
      },
    );
  }

  /// + 新建词组合
  Widget _buildNewComboButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    void openCreateDialog() => PromptComboEditDialog.show(
      context,
      viewModel: widget.viewModel,
      initialCategory:
          _selectedCategory != '全部' && !_isInboxSelected
          ? _selectedCategory
          : null,
      initialSeries: _activeSeriesFilter,
    );

    if (compact) {
      return AppIconButton(
        icon: Icons.add_rounded,
        size: 34,
        iconSize: 18,
        variant: AppIconButtonVariant.primary,
        tooltip: l10n.libraryNewCombo,
        onPressed: openCreateDialog,
      );
    }
    return SizedBox(
      height: 34,
      child: AppActionButton(
        icon: Icons.add_rounded,
        iconSize: 16,
        label: l10n.libraryNewCombo,
        variant: AppActionButtonVariant.primary,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 0),
        onPressed: openCreateDialog,
      ),
    );
  }

  /// 返回工作台
  Widget _buildCloseButton(BuildContext context, {required bool compact}) {
    final l10n = context.l10n;
    if (compact) {
      return AppIconButton(
        key: const Key('library_close_button'),
        icon: Icons.arrow_back_rounded,
        size: 30,
        iconSize: 17,
        variant: AppIconButtonVariant.ghost,
        tooltip: l10n.libraryReturnToWorkbench,
        onPressed: widget.onClose,
      );
    }
    return Tooltip(
      message: l10n.libraryReturnToWorkbench,
      child: AppActionButton(
        key: const Key('library_close_button'),
        icon: Icons.arrow_back_rounded,
        iconSize: 15,
        label: l10n.libraryReturn,
        variant: AppActionButtonVariant.ghost,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        onPressed: widget.onClose,
      ),
    );
  }

  IconData _getCategoryIcon(String cat) {
    return switch (cat.trim().toLowerCase()) {
      '全部' || 'all' => Icons.apps_outlined,
      '角色' || 'character' => Icons.person_outline,
      '风格' || 'style' => Icons.palette_outlined,
      '服装' || 'attire' || 'clothing' => Icons.checkroom_outlined,
      '构图' || 'composition' => Icons.crop_free_outlined,
      '环境' || 'environment' || 'background' => Icons.landscape_outlined,
      '特效' || 'effect' || 'effects' => Icons.auto_awesome_outlined,
      _ => Icons.label_outline,
    };
  }

  int _resolveColumnCount(double usableWidth, {required bool isNarrow}) {
    if (!isNarrow) {
      return (usableWidth / 264.0).floor().clamp(1, 8);
    }
    if (usableWidth >= 480) return 3;
    if (usableWidth >= 280) return 2;
    return 1;
  }

  List<_GalleryCardItem> _buildGalleryItems(List<PromptComboEntry> entries) {
    if (!_groupBySeries || _activeSeriesFilter != null) {
      return [for (final e in entries) _GalleryCardItem.entry(e)];
    }

    // 统计当前过滤集内各系列的成员列表，2 项及以上的系列自动折叠为堆叠卡片，
    // 保留首次出现位置以维持用户的自然浏览顺序。
    final seriesBuckets = <String, List<PromptComboEntry>>{};
    final seriesNames = <String, String>{};
    for (final e in entries) {
      final raw = e.series.trim();
      if (raw.isEmpty) continue;
      final key = raw.toLowerCase();
      seriesNames.putIfAbsent(key, () => raw);
      seriesBuckets.putIfAbsent(key, () => <PromptComboEntry>[]).add(e);
    }

    final emittedSeries = <String>{};
    final items = <_GalleryCardItem>[];
    for (final e in entries) {
      final raw = e.series.trim();
      final key = raw.toLowerCase();
      final bucket = raw.isNotEmpty ? seriesBuckets[key] : null;
      if (bucket != null && bucket.length >= 2) {
        if (emittedSeries.add(key)) {
          items.add(
            _GalleryCardItem.series(
              PromptLibrarySeriesGroup(
                name: seriesNames[key]!,
                entries: List<PromptComboEntry>.unmodifiable(bucket),
              ),
            ),
          );
        }
      } else {
        items.add(_GalleryCardItem.entry(e));
      }
    }

    final sortMode = widget.viewModel.promptLibrarySortMode;
    final keepSearchRelevance =
        _searchQuery.trim().isNotEmpty &&
        sortMode == PromptLibrarySortMode.newest;
    if (!keepSearchRelevance && items.length > 1) {
      DateTime maxCreated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.createdAt)
                .reduce((a, b) => a.isAfter(b) ? a : b)
          : item.entry!.createdAt;
      DateTime minCreated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.createdAt)
                .reduce((a, b) => a.isBefore(b) ? a : b)
          : item.entry!.createdAt;
      DateTime maxUpdated(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => e.updatedAt)
                .reduce((a, b) => a.isAfter(b) ? a : b)
          : item.entry!.updatedAt;
      bool hasFav(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries.any((e) => e.isFavorite)
          : item.entry!.isFavorite;
      String sortName(_GalleryCardItem item) =>
          (item.isSeries ? item.series!.name : item.entry!.title)
              .trim()
              .toLowerCase();
      int catRank(_GalleryCardItem item) => item.isSeries
          ? item.series!.entries
                .map((e) => PromptLibrarySearchService.categorySortRank(e.category))
                .reduce((a, b) => a < b ? a : b)
          : PromptLibrarySearchService.categorySortRank(item.entry!.category);

      items.sort((a, b) {
        return switch (sortMode) {
          PromptLibrarySortMode.newest => maxCreated(b).compareTo(maxCreated(a)),
          PromptLibrarySortMode.oldest => minCreated(a).compareTo(minCreated(b)),
          PromptLibrarySortMode.recentlyUpdated =>
            maxUpdated(b).compareTo(maxUpdated(a)),
          PromptLibrarySortMode.favoriteFirst => () {
            final fa = hasFav(a);
            final fb = hasFav(b);
            if (fa != fb) return fa ? -1 : 1;
            return maxCreated(b).compareTo(maxCreated(a));
          }(),
          PromptLibrarySortMode.titleAsc => sortName(a).compareTo(sortName(b)),
          PromptLibrarySortMode.titleDesc => sortName(b).compareTo(sortName(a)),
          PromptLibrarySortMode.category => () {
            final ra = catRank(a);
            final rb = catRank(b);
            if (ra != rb) return ra.compareTo(rb);
            return maxCreated(b).compareTo(maxCreated(a));
          }(),
        };
      });
    }
    return items;
  }
}
