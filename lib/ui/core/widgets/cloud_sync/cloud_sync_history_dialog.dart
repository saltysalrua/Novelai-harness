part of 'cloud_sync_diff_dialog.dart';

/// 可复用的云同步历史与 Diff 回看视图（零弹窗嵌套核心组件）。
///
/// - `compact: false`：宽屏双栏（左滑块导航 + 右详情圆角卡片），窄屏自动退化为顶部横向记录条，
///   适合直接嵌入设置页云同步 Tab 或独立弹窗。
/// - `compact: true`：两级单向钻取（列表 ↔ 单条明细，复用 [AppPageStack]），
///   适合嵌入侧边栏 / 移动端顶栏轻量锚定浮窗。
class CloudSyncHistoryView extends StatefulWidget {
  final List<CloudSyncHistoryRecord> history;
  final int initialIndex;
  final bool compact;
  final bool openDetailInitially;
  final int navigationEpoch;
  final double compactTopInset;
  final EdgeInsetsGeometry? widePadding;

  const CloudSyncHistoryView({
    super.key,
    required this.history,
    this.initialIndex = 0,
    this.compact = false,
    this.openDetailInitially = false,
    this.navigationEpoch = 0,
    this.compactTopInset = 0,
    this.widePadding,
  });

  @override
  State<CloudSyncHistoryView> createState() => _CloudSyncHistoryViewState();
}

class _CloudSyncHistoryViewState extends State<CloudSyncHistoryView> {
  late int _selectedIndex;
  late bool _compactShowingDetail;
  _DiffFilter _filter = _DiffFilter.all;
  final Set<String> _expandedIds = {};
  final ValueNotifier<int?> _hoveredIndex = ValueNotifier<int?>(null);
  late final SmoothWheelScrollController _listScroll =
      SmoothWheelScrollController();
  late final SmoothWheelScrollController _detailScroll =
      SmoothWheelScrollController();

  String? _cachedRecordId;
  _DiffFilter? _cachedFilter;
  ({int upload, int download, int delete, int skip}) _cachedCounts = (
    upload: 0,
    download: 0,
    delete: 0,
    skip: 0,
  );
  List<CloudSyncDiffItem> _cachedFiltered = const [];
  List<CloudSyncDiffItem> _cachedExpandableFiltered = const [];
  List<_DiffListRow> _cachedRows = const [];

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.history.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.history.length - 1);
    _compactShowingDetail =
        widget.compact &&
        widget.openDetailInitially &&
        widget.history.isNotEmpty;
  }

  @override
  void didUpdateWidget(covariant CloudSyncHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.history.isEmpty) {
      _selectedIndex = 0;
      _compactShowingDetail = false;
      _cachedRecordId = null;
      _cachedFilter = null;
      return;
    }
    if (widget.history != oldWidget.history) {
      _cachedRecordId = null;
      _cachedFilter = null;
    }
    if (widget.navigationEpoch != oldWidget.navigationEpoch) {
      _selectedIndex = widget.initialIndex.clamp(0, widget.history.length - 1);
      _compactShowingDetail = widget.compact && widget.openDetailInitially;
      _filter = _DiffFilter.all;
      _cachedRecordId = null;
      _cachedFilter = null;
      if (_detailScroll.hasClients) {
        _detailScroll.jumpTo(0);
      }
    } else if (_selectedIndex >= widget.history.length) {
      _selectedIndex = widget.history.length - 1;
    }
  }

  @override
  void dispose() {
    _hoveredIndex.dispose();
    _listScroll.dispose();
    _detailScroll.dispose();
    super.dispose();
  }

  void _selectRecord(int index, {bool openCompactDetail = false}) {
    final safeIdx = index.clamp(0, widget.history.length - 1);
    setState(() {
      _selectedIndex = safeIdx;
      _filter = _DiffFilter.all;
      _cachedRecordId = null;
      _cachedFilter = null;
      if (widget.compact && openCompactDetail) {
        _compactShowingDetail = true;
      }
    });
    if (_detailScroll.hasClients) {
      _detailScroll.jumpTo(0);
    }
  }

  void _ensureDetailCache(CloudSyncHistoryRecord selected) {
    if (_cachedRecordId == selected.id && _cachedFilter == _filter) return;
    final items = selected.items;
    if (_cachedRecordId != selected.id) {
      var upload = 0;
      var download = 0;
      var delete = 0;
      var skip = 0;
      for (final i in items) {
        final res = i.appliedResolution;
        if (res == CloudSyncResolution.skip) {
          skip++;
        } else if (res == CloudSyncResolution.keepLocal) {
          if (i.action == CloudSyncDiffAction.deleteRemote) {
            delete++;
          } else {
            upload++;
          }
        } else if (res == CloudSyncResolution.keepRemote) {
          if (i.action == CloudSyncDiffAction.deleteLocal) {
            delete++;
          } else {
            download++;
          }
        }
      }
      _cachedCounts = (
        upload: upload,
        download: download,
        delete: delete,
        skip: skip,
      );
    }

    final filtered = items
        .where((item) {
          final res = item.appliedResolution ?? item.defaultResolution;
          return switch (_filter) {
            _DiffFilter.all => true,
            _DiffFilter.conflict => item.isConflict,
            _DiffFilter.upload =>
              res == CloudSyncResolution.keepLocal &&
                  item.action != CloudSyncDiffAction.deleteRemote,
            _DiffFilter.download =>
              res == CloudSyncResolution.keepRemote &&
                  item.action != CloudSyncDiffAction.deleteLocal,
            _DiffFilter.delete =>
              (res == CloudSyncResolution.keepLocal &&
                      item.action == CloudSyncDiffAction.deleteRemote) ||
                  (res == CloudSyncResolution.keepRemote &&
                      item.action == CloudSyncDiffAction.deleteLocal),
            _DiffFilter.skipped => res == CloudSyncResolution.skip,
          };
        })
        .toList(growable: false);

    final expandableFiltered = [
      for (final item in filtered)
        if (_itemHasDetails(item)) item,
    ];

    final grouped = <CloudSyncScope, List<CloudSyncDiffItem>>{};
    for (final item in filtered) {
      grouped.putIfAbsent(item.scope, () => []).add(item);
    }

    final rows = <_DiffListRow>[];
    for (final scope in CloudSyncScope.orderedAll) {
      final scopeItems = grouped[scope];
      if (scopeItems == null || scopeItems.isEmpty) continue;
      rows.add(_DiffScopeHeaderRow(scope, scopeItems.length));
      for (final item in scopeItems) {
        rows.add(_DiffItemRow('${selected.id}:${item.id}', item));
      }
      rows.add(_DiffSpacerRow('spacer:${selected.id}:${scope.id}'));
    }

    _cachedRecordId = selected.id;
    _cachedFilter = _filter;
    _cachedFiltered = filtered;
    _cachedExpandableFiltered = expandableFiltered;
    _cachedRows = rows;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final history = widget.history;

    if (history.isEmpty) {
      return Center(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.xl,
            28 + (widget.compact ? widget.compactTopInset : 0),
            AppSpacing.xl,
            28,
          ),
          child: AppEmptyState(
            icon: Icons.history_rounded,
            title: l10n.cloudSyncHistoryEmpty,
          ),
        ),
      );
    }

    final safeIdx = _selectedIndex.clamp(0, history.length - 1);
    final selected = history[safeIdx];

    if (widget.compact) {
      return AppPageStack(
        index: _compactShowingDetail ? 1 : 0,
        itemCount: 2,
        itemBuilder: (context, pageIndex) {
          if (pageIndex == 0) {
            return _buildCompactList(context, history: history);
          }
          return _buildCompactDetail(context, selected);
        },
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 640;
        final detailCard = Container(
          margin:
              widget.widePadding ??
              (isNarrow
                  ? const EdgeInsets.fromLTRB(14, AppSpacing.xs, 14, 14)
                  : const EdgeInsets.fromLTRB(
                      AppSpacing.xs,
                      2,
                      AppSpacing.lg,
                      AppSpacing.lg,
                    )),
          decoration: BoxDecoration(
            color: colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.xl),
            border: Border.all(color: colors.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: _buildDetailPane(context, selected),
        );

        if (isNarrow) {
          final textScale = MediaQuery.textScalerOf(
            context,
          ).scale(1.0).clamp(1.0, 1.5);
          final stripHeight = (62.0 * textScale).ceilToDouble() + 8.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: stripHeight,
                child: _buildHorizontalSelector(
                  context,
                  history: history,
                  selectedIndex: safeIdx,
                ),
              ),
              Expanded(child: detailCard),
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 222,
              child: _buildVerticalSelector(
                context,
                history: history,
                selectedIndex: safeIdx,
              ),
            ),
            Expanded(child: detailCard),
          ],
        );
      },
    );
  }

  /// 紧凑浮窗模式第 0 页：竖排记录卡片列表，点击钻入单条详情
  Widget _buildCompactList(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    return ListView.separated(
      controller: _listScroll,
      padding: EdgeInsets.fromLTRB(
        14,
        AppSpacing.sm + widget.compactTopInset,
        14,
        14,
      ),
      itemCount: history.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, idx) {
        final rec = history[idx];
        final deleted = rec.deletedLocalCount + rec.deletedRemoteCount;
        final timeStr = DateFormat(
          'MM-dd HH:mm',
        ).format(rec.syncedAt.toLocal());
        final modeLabel = cloudSyncModeLabel(l10n, rec);
        return AppTactileSurface(
          tier: AppTactileTier.row,
          onTap: () => _selectRecord(idx, openCompactDetail: true),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          backgroundColor: colors.elevatedBackground,
          hoverColor: colors.mutedBackground.withValues(alpha: 0.75),
          borderColor: colors.borderSubtle,
          hoverBorderColor: colors.borderHover,
          borderRadius: BorderRadius.circular(AppRadius.md),
          semanticLabel: '$timeStr $modeLabel',
          semanticButton: true,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          timeStr,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                        ),
                        const SizedBox(width: 6),
                        AppBadge(
                          label: modeLabel,
                          variant: rec.isAuto
                              ? AppBadgeVariant.neutral
                              : AppBadgeVariant.primary,
                          shape: AppBadgeShape.pill,
                          animate: false,
                          fontSize: 9.5,
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (rec.hasChanges) ...[
                          CloudSyncDeltaSummary(
                            pushed: rec.pushedCount,
                            pulled: rec.pulledCount,
                            deleted: deleted,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                        ] else ...[
                          Icon(
                            Icons.check_circle_outline_rounded,
                            size: 12.5,
                            color: colors.success,
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Text(
                          l10n.cloudSyncHistoryRequestsLabel(rec.httpRequests),
                          style: TextStyle(
                            fontSize: 11,
                            color: colors.textMuted,
                          ),
                        ),
                        if (rec.skippedCount > 0) ...[
                          const SizedBox(width: 6),
                          Text(
                            '⊘${rec.skippedCount}',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (rec.warnings.isNotEmpty) ...[
                Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  color: colors.warning,
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: colors.textMuted,
              ),
            ],
          ),
        );
      },
    );
  }

  /// 紧凑浮窗模式第 1 页：带返回条的单条同步明细
  Widget _buildCompactDetail(
    BuildContext context,
    CloudSyncHistoryRecord selected,
  ) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            10,
            AppSpacing.xs + widget.compactTopInset,
            AppSpacing.md,
            AppSpacing.xs,
          ),
          child: Row(
            children: [
              AppActionButton(
                icon: Icons.arrow_back_rounded,
                label: l10n.cloudSyncHistoryBackToList,
                variant: AppActionButtonVariant.ghost,
                height: 28,
                iconSize: 15,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
                onPressed: () => setState(() => _compactShowingDetail = false),
              ),
              const Spacer(),
              Text(
                DateFormat('MM-dd HH:mm').format(selected.syncedAt.toLocal()),
                style: TextStyle(fontSize: 11.5, color: colors.textMuted),
              ),
            ],
          ),
        ),
        Expanded(
          child: _buildDetailPane(context, selected, compactPadding: true),
        ),
      ],
    );
  }

  /// 桌面端左侧无框导航：
  /// - 底层瞬时 Hover（零淡入淡出，快速划过不闪烁）
  /// - 中层唯一 `AnimatedPositioned` 选中胶囊沿 Y 轴顺滑滑动
  /// - 顶层内容无水波纹、无文字渐变延迟
  Widget _buildVerticalSelector(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
    required int selectedIndex,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    final textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 1.5);
    final itemHeight = (62.0 * textScale).ceilToDouble();
    const gap = 4.0;
    final pitch = itemHeight + gap;

    return MouseRegion(
      onExit: (_) => _hoveredIndex.value = null,
      child: SingleChildScrollView(
        controller: _listScroll,
        padding: const EdgeInsets.fromLTRB(14, 2, AppSpacing.sm, AppSpacing.lg),
        child: Stack(
          children: [
            // 1. 瞬时 Hover 背景层（置于选中胶囊下方，点击滑入过程中无空白闪烁）
            ValueListenableBuilder<int?>(
              valueListenable: _hoveredIndex,
              builder: (context, hoveredIdx, _) {
                if (hoveredIdx == null ||
                    hoveredIdx < 0 ||
                    hoveredIdx >= history.length) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  top: hoveredIdx * pitch,
                  left: 0,
                  right: 0,
                  height: itemHeight,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.mutedBackground.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                    ),
                  ),
                );
              },
            ),

            // 2. 平滑滑动选中胶囊（仅位移动画，不做透明度淡入淡出）
            AnimatedPositioned(
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.fast,
              ),
              curve: AppMotionCurves.smoothOut,
              top: selectedIndex * pitch,
              left: 0,
              right: 0,
              height: itemHeight,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.primaryTint,
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                ),
              ),
            ),

            // 3. 记录项列表（零水波纹、瞬时交互）
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var idx = 0; idx < history.length; idx++) ...[
                  if (idx > 0) const SizedBox(height: gap),
                  SizedBox(
                    height: itemHeight,
                    child: MouseRegion(
                      cursor: SystemMouseCursors.click,
                      onEnter: (_) => _hoveredIndex.value = idx,
                      onExit: (_) {
                        if (_hoveredIndex.value == idx) {
                          _hoveredIndex.value = null;
                        }
                      },
                      child: AppTactilePressable(
                        tier: AppTactileTier.row,
                        onTap: () => _selectRecord(idx),
                        semanticSelected: idx == selectedIndex,
                        child: _HistoryRecordRowContent(
                          record: history[idx],
                          modeLabel: cloudSyncModeLabel(l10n, history[idx]),
                          isSelected: idx == selectedIndex,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 窄屏顶部横向记录条（瞬时切换、无水波纹闪烁）
  Widget _buildHorizontalSelector(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
    required int selectedIndex,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 6),
      itemCount: history.length,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
      itemBuilder: (context, idx) {
        final isSel = idx == selectedIndex;
        return SizedBox(
          width: 172,
          child: AppTactileSurface(
            tier: AppTactileTier.card,
            onTap: () => _selectRecord(idx),
            backgroundColor: isSel ? colors.primaryTint : colors.cardBackground,
            hoverColor: isSel
                ? colors.primaryTint
                : colors.mutedBackground.withValues(alpha: 0.6),
            borderColor: isSel
                ? colors.primary.withValues(alpha: 0.35)
                : colors.borderSubtle,
            hoverBorderColor: isSel
                ? colors.primary.withValues(alpha: 0.45)
                : colors.borderHover,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            semanticSelected: isSel,
            child: _HistoryRecordRowContent(
              record: history[idx],
              modeLabel: cloudSyncModeLabel(l10n, history[idx]),
              isSelected: isSel,
            ),
          ),
        );
      },
    );
  }

  Widget _buildDetailPane(
    BuildContext context,
    CloudSyncHistoryRecord selected, {
    bool compactPadding = false,
  }) {
    final l10n = context.l10n;
    final colors = context.colors;
    final items = selected.items;
    _ensureDetailCache(selected);

    final uploadCount = _cachedCounts.upload;
    final downloadCount = _cachedCounts.download;
    final deleteCount = _cachedCounts.delete;
    final skippedCount = _cachedCounts.skip;
    final filtered = _cachedFiltered;
    final expandableFiltered = _cachedExpandableFiltered;
    final allExpanded =
        expandableFiltered.isNotEmpty &&
        expandableFiltered.every(
          (i) => _expandedIds.contains('${selected.id}:${i.id}'),
        );

    final totalDeleted =
        selected.deletedLocalCount + selected.deletedRemoteCount;
    final hasBlobs = selected.uploadedBlobs > 0 || selected.downloadedBlobs > 0;
    final hPad = compactPadding ? 12.0 : 16.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            compactPadding ? AppSpacing.xs : 14,
            hPad,
            compactPadding ? AppSpacing.sm : 10,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SettingsSoftContainer(
                padding: EdgeInsets.symmetric(
                  horizontal: compactPadding ? 10 : AppSpacing.md,
                  vertical: compactPadding ? AppSpacing.sm : 10,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppBadge(
                          label: cloudSyncModeLabel(l10n, selected),
                          variant: selected.isAuto
                              ? AppBadgeVariant.neutral
                              : AppBadgeVariant.primary,
                          shape: AppBadgeShape.pill,
                          animate: false,
                        ),
                        if (!compactPadding)
                          Text(
                            DateFormat(
                              'yyyy-MM-dd HH:mm:ss',
                            ).format(selected.syncedAt.toLocal()),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                        if (selected.pushedCount > 0 ||
                            selected.pulledCount > 0 ||
                            totalDeleted > 0)
                          CloudSyncDeltaSummary(
                            pushed: selected.pushedCount,
                            pulled: selected.pulledCount,
                            deleted: totalDeleted,
                            spacing: 8,
                            runSpacing: 6,
                          ),
                        if (hasBlobs)
                          CloudSyncDeltaMetric(
                            icon: Icons.attachment_rounded,
                            label:
                                '↑${selected.uploadedBlobs}/↓${selected.downloadedBlobs}',
                            color: colors.textSecondary,
                          ),
                        Text(
                          l10n.cloudSyncHistoryRequestsLabel(
                            selected.httpRequests,
                          ),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (selected.warnings.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      CloudSyncWarningBanner(
                        warnings: selected.warnings,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 6,
                        ),
                        borderRadius: AppRadius.sm,
                        iconSize: 14,
                        gap: 6,
                        fontSize: 11.5,
                      ),
                    ],
                  ],
                ),
              ),
              if (items.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    CloudSyncDiffFilterBar<_DiffFilter>(
                      selectedValue: _filter,
                      onValueChanged: (v) => setState(() => _filter = v),
                      allValue: _DiffFilter.all,
                      totalCount: items.length,
                      uploadValue: _DiffFilter.upload,
                      uploadCount: uploadCount,
                      downloadValue: _DiffFilter.download,
                      downloadCount: downloadCount,
                      deleteValue: _DiffFilter.delete,
                      deleteCount: deleteCount,
                      skippedValue: _DiffFilter.skipped,
                      skippedCount: skippedCount,
                    ),
                    if (expandableFiltered.isNotEmpty)
                      AppActionButton(
                        icon: allExpanded
                            ? Icons.unfold_less_rounded
                            : Icons.unfold_more_rounded,
                        label: allExpanded
                            ? l10n.cloudSyncDiffCollapseAll
                            : l10n.cloudSyncDiffExpandAll,
                        variant: AppActionButtonVariant.ghost,
                        height: 28,
                        iconSize: 14,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                        ),
                        onPressed: () => setState(() {
                          if (allExpanded) {
                            for (final i in expandableFiltered) {
                              _expandedIds.remove('${selected.id}:${i.id}');
                            }
                          } else {
                            for (final i in expandableFiltered) {
                              _expandedIds.add('${selected.id}:${i.id}');
                            }
                          }
                        }),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: AppEmptyState(
                    icon: Icons.check_circle_outline_rounded,
                    title: items.isEmpty
                        ? l10n.cloudSyncSummaryUpToDate(selected.httpRequests)
                        : l10n.cloudSyncDiffNoMatchingItems,
                  ),
                )
              : Stack(
                  children: [
                    ListView.builder(
                      controller: _detailScroll,
                      padding: EdgeInsets.fromLTRB(
                        hPad,
                        AppSpacing.sm,
                        hPad,
                        14,
                      ),
                      itemCount: _cachedRows.length,
                      itemBuilder: (context, index) {
                        final row = _cachedRows[index];
                        return switch (row) {
                          _DiffConflictHeaderRow(:final count) =>
                            _ScopeGroupHeader(
                              key: ValueKey<String>(row.rowKey),
                              title: l10n.cloudSyncDiffActionConflict,
                              icon: Icons.warning_amber_rounded,
                              accentColor: colors.warning,
                              count: count,
                            ),
                          _DiffScopeHeaderRow(:final scope, :final count) =>
                            _ScopeGroupHeader(
                              key: ValueKey<String>(row.rowKey),
                              title: cloudSyncScopeLabel(l10n, scope),
                              icon: cloudSyncScopeIcon(scope),
                              count: count,
                            ),
                          _DiffItemRow(:final item) => _DiffItemCard(
                            key: ValueKey<String>(row.rowKey),
                            item: item,
                            resolution:
                                item.appliedResolution ??
                                item.defaultResolution,
                            expanded: _expandedIds.contains(row.rowKey),
                            interactive: false,
                            onToggleExpand: () => setState(() {
                              if (!_expandedIds.remove(row.rowKey)) {
                                _expandedIds.add(row.rowKey);
                              }
                            }),
                            onResolutionChanged: (_) {},
                          ),
                          _DiffSpacerRow() => SizedBox(
                            key: ValueKey<String>(row.rowKey),
                            height: 10,
                          ),
                        };
                      },
                    ),
                    const Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AppEdgeScrim(
                        side: AppEdgeScrimSide.top,
                        height: 14,
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

/// 兼容外框：需要独立弹窗查看同步历史时直接包装 [CloudSyncHistoryView]。
class CloudSyncHistoryDialog extends StatelessWidget {
  final List<CloudSyncHistoryRecord> history;
  final int initialIndex;

  const CloudSyncHistoryDialog({
    super.key,
    required this.history,
    this.initialIndex = 0,
  });

  static Future<void> show(
    BuildContext context, {
    required List<CloudSyncHistoryRecord> history,
    int initialIndex = 0,
  }) {
    return AppDialogScaffold.show<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) =>
          CloudSyncHistoryDialog(history: history, initialIndex: initialIndex),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    if (history.isEmpty) {
      return AppDialogScaffold(
        title: l10n.cloudSyncHistoryTitle,
        width: 480,
        radius: AppRadius.xl,
        minimalChrome: true,
        body: CloudSyncHistoryView(history: history),
      );
    }

    return AppDialogScaffold(
      title: l10n.cloudSyncHistoryTitle,
      width: 860,
      maxHeight: 680,
      radius: AppRadius.xl,
      surfaceColor: colors.canvasBackground,
      minimalChrome: true,
      body: CloudSyncHistoryView(history: history, initialIndex: initialIndex),
    );
  }
}

class _HistoryRecordRowContent extends StatelessWidget {
  final CloudSyncHistoryRecord record;
  final String modeLabel;
  final bool isSelected;

  const _HistoryRecordRowContent({
    required this.record,
    required this.modeLabel,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final timeStr = DateFormat('MM-dd HH:mm').format(record.syncedAt.toLocal());
    final deleted = record.deletedLocalCount + record.deletedRemoteCount;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 11,
        vertical: AppSpacing.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  timeStr,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.25,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? colors.primary : colors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                modeLabel,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  color: isSelected
                      ? colors.primary.withValues(alpha: 0.85)
                      : colors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              if (record.hasChanges) ...[
                CloudSyncDeltaSummary(
                  pushed: record.pushedCount,
                  pulled: record.pulledCount,
                  deleted: deleted,
                ),
                const SizedBox(width: 6),
              ] else ...[
                Icon(
                  Icons.check_circle_outline_rounded,
                  size: 12,
                  color: colors.success,
                ),
                const SizedBox(width: AppSpacing.xs),
                Text(
                  context.l10n.cloudSyncHistoryRequestsLabel(
                    record.httpRequests,
                  ),
                  style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                ),
              ],
              if (record.skippedCount > 0) ...[
                const SizedBox(width: AppSpacing.xs),
                Text(
                  '⊘${record.skippedCount}',
                  style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                ),
              ],
              const Spacer(),
              if (record.warnings.isNotEmpty)
                Icon(
                  Icons.warning_amber_rounded,
                  size: 12.5,
                  color: colors.warning,
                ),
            ],
          ),
        ],
      ),
    );
  }
}
