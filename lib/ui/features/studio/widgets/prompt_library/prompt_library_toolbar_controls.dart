part of '../prompt_library_view.dart';

/// 词库工具栏次级控件：待整理工具条、同步按钮、管理菜单与分列计算
extension _PromptLibraryToolbarControls on _PromptLibraryViewState {
  Widget _buildInboxToolbar(BuildContext context, int inboxCount) {
    final l10n = context.l10n;
    return ListenableBuilder(
      listenable: widget.viewModel.inboxOrganizerStatusNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.inboxOrganizer.isOrganizing;
        final hasLogs = vm.inboxOrganizer.hasLogs;
        return LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 600;
            return Padding(
              padding: isNarrow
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
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xsSm,
                      ),
                      onPressed: vm.inboxOrganizer.abort,
                    )
                  else
                    AppActionButton(
                      key: const Key('library_inbox_organize_all_button'),
                      icon: Icons.auto_awesome_outlined,
                      iconSize: 15,
                      label: l10n.libraryInboxAskAgentAll,
                      variant: AppActionButtonVariant.primary,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xsSm,
                      ),
                      onPressed: inboxCount > 0
                          ? _askAgentToOrganizeInbox
                          : null,
                    ),
                  AppActionButton(
                    key: const Key('library_inbox_organizer_settings_button'),
                    icon: Icons.tune_rounded,
                    iconSize: 15,
                    label: l10n.libraryInboxOrganizerSettings,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.smMd,
                      vertical: AppSpacing.xsSm,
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
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.xsSm,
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
                      label: l10n.clear,
                      variant: AppActionButtonVariant.ghost,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.smMd,
                        vertical: AppSpacing.xsSm,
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
      listenable: widget.viewModel.inboxOrganizerStatusNotifier,
      builder: (context, _) {
        final vm = widget.viewModel;
        final running = vm.inboxOrganizer.isOrganizing;
        final hasLogs = vm.inboxOrganizer.hasLogs;
        if (!running && !hasLogs && !_showOrganizerLogs) {
          return const SizedBox.shrink();
        }
        final l10n = context.l10n;
        final label = _showOrganizerLogs
            ? l10n.libraryInboxHideLogs
            : l10n.libraryInboxViewLogs;

        if (compact) {
          return Padding(
            padding: const EdgeInsets.only(right: AppSpacing.xsSm),
            child: AppIconButton(
              key: const Key('library_header_toggle_logs_button'),
              icon: _showOrganizerLogs
                  ? Icons.expand_less_rounded
                  : Icons.terminal_rounded,
              size: 34,
              iconSize: 17,
              variant: _showOrganizerLogs
                  ? AppIconButtonVariant.primary
                  : AppIconButtonVariant.tonal,
              tooltip: label,
              onPressed: () =>
                  _mutateState(() => _showOrganizerLogs = !_showOrganizerLogs),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.only(right: AppSpacing.sm),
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
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: 0,
              ),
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
    final syncing = vm.library.isSyncing;
    final stage = vm.library.syncStage;
    final autoOn =
        vm.library.isAutoSyncEnabled && vm.library.syncConfig.isConfigured;
    final syncErr = vm.library.lastSyncError;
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
        variant: AppIconButtonVariant.tonal,
        tooltip: tooltip,
        onPressed: syncing
            ? null
            : () => _handleSync(PromptLibrarySyncMode.merge),
      );
    }

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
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
      showAppContextMenu(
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
            variant: AppIconButtonVariant.tonal,
            tooltip: l10n.libraryDataManagement,
            onPressed: () => openMenu(btnContext),
          );
        }
        return AppTooltip(
          triggerMode: TooltipTriggerMode.longPress,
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
          _selectedCategory != PromptComboCategories.allSentinel &&
              !_isInboxSelected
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
    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: l10n.libraryReturnToWorkbench,
      child: AppActionButton(
        key: const Key('library_close_button'),
        icon: Icons.arrow_back_rounded,
        iconSize: 15,
        label: l10n.commonBack,
        variant: AppActionButtonVariant.ghost,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xsSm,
        ),
        onPressed: widget.onClose,
      ),
    );
  }

  IconData _getCategoryIcon(String cat) {
    return switch (cat.trim().toLowerCase()) {
      PromptComboCategories.allSentinel || '全部' || 'all' => Icons.apps_outlined,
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

    final sortMode = widget.viewModel.library.sortMode;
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
                .map(
                  (e) => widget.viewModel.library.categorySortRank(e.category),
                )
                .reduce((a, b) => a < b ? a : b)
          : widget.viewModel.library.categorySortRank(item.entry!.category);

      items.sort((a, b) {
        return switch (sortMode) {
          PromptLibrarySortMode.newest => maxCreated(
            b,
          ).compareTo(maxCreated(a)),
          PromptLibrarySortMode.oldest => minCreated(
            a,
          ).compareTo(minCreated(b)),
          PromptLibrarySortMode.recentlyUpdated => maxUpdated(
            b,
          ).compareTo(maxUpdated(a)),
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
