part of '../prompt_library_view.dart';

/// 词库瀑布流画廊、待整理区瀑布流与空状态视图分部
extension _PromptLibraryGalleries on _PromptLibraryViewState {
  void _ensureGalleryDerivedData(List<PromptComboEntry> entries) {
    _filterCache.ensureGalleryDerivedData(
      entries,
      groupBySeries: _groupBySeries,
      activeSeriesFilter: _activeSeriesFilter,
      sortMode: widget.viewModel.library.sortMode,
      searchQuery: _searchQuery,
      buildGalleryItems: _buildGalleryItems,
      onGalleryRebuilt: _masonry.pruneGalleryMeasuredHeights,
    );
  }

  Widget _buildMasonryGallery(List<PromptComboEntry> entries) {
    _ensureGalleryDerivedData(entries);
    final galleryItems = _filterCache.galleryItems;
    final linkedEntriesById = _filterCache.linkedEntriesById;

    return _PromptLibraryVirtualizedMasonry<_GalleryCardItem>(
      items: galleryItems,
      layoutCache: _masonry.galleryLayoutCache,
      tracker: _masonry,
      scrollController: _gridScrollController,
      isMounted: () => mounted,
      resolveColumnCount: _resolveColumnCount,
      itemKeyOf: (item) => item.isSeries
          ? _PromptLibraryMasonryTracker.seriesItemKey(item.series!)
          : _PromptLibraryMasonryTracker.comboItemKey(item.entry!),
      itemSignatureOf: (item) => item.isSeries
          ? _PromptLibraryMasonryTracker.seriesContentSignature(item.series!)
          : _PromptLibraryMasonryTracker.comboContentSignature(
              item.entry!,
              linkedEntriesById[item.entry!.id]?.length ?? 0,
            ),
      estimateHeight: (item, columnWidth, compact) => item.isSeries
          ? _estimateSeriesCardHeight(
              item.series!,
              columnWidth,
              compact: compact,
            )
          : _estimateCardHeight(
              item.entry!,
              columnWidth,
              compact: compact,
              linkedCount: linkedEntriesById[item.entry!.id]?.length ?? 0,
            ),
      itemBuilder: (item, isCompactCard, loadImage) {
        if (item.isSeries) {
          final group = item.series!;
          return RepaintBoundary(
            child: PromptSeriesCard(
              group: group,
              compact: isCompactCard,
              loadImage: loadImage,
              onOpen: () => _openSeries(group.name),
              onSendToAgent: () => _sendSeriesToAgent(group.name),
              onManageMembers: () =>
                  _manageSeriesMembers(initialSeriesName: group.name),
              onRename: () => _renameSeries(group.name),
              onDissolve: () => _confirmDissolveSeries(group.name),
            ),
          );
        }
        final entry = item.entry!;
        return RepaintBoundary(
          child: PromptComboCard(
            combo: entry,
            linkedEntries: linkedEntriesById[entry.id] ?? const [],
            onTapLinkedEntry: (linked) {
              PromptComboEditDialog.show(
                context,
                viewModel: widget.viewModel,
                initialEntry: linked,
              );
            },
            onTapSeries: entry.hasSeries
                ? () => _openSeries(entry.series)
                : null,
            onAssignSeries: () => _assignSingleEntryToSeries(entry),
            compact: isCompactCard,
            loadImage: loadImage,
            onApply: (replace, asChar) =>
                _applyCombo(entry, replace: replace, asCharacter: asChar),
            onApplyStyle: entry.isStyle
                ? (replace) => _applyStyleCombo(entry, replace: replace)
                : null,
            onSelectiveApply: entry.hasReferenceGuides
                ? () => _handleSelectiveApply(entry)
                : null,
            onAddCharacterSelective:
                entry.isCharacter && entry.hasReferenceGuides
                ? () => _handleSelectiveApply(entry, initialAsCharacter: true)
                : null,
            onApplyPreciseRefsOnly: entry.hasPreciseReferences
                ? () => _applyReferencesOnly(entry, precise: true, vibe: false)
                : null,
            onApplyVibesOnly: entry.hasVibeReferences
                ? () => _applyReferencesOnly(entry, precise: false, vibe: true)
                : null,
            onSendToAgent: () => _sendComboToAgent(entry),
            onEdit: () {
              PromptComboEditDialog.show(
                context,
                viewModel: widget.viewModel,
                initialEntry: entry,
              );
            },
            onDelete: () => _confirmDelete(entry),
          ),
        );
      },
    );
  }

  double _estimateSeriesCardHeight(
    PromptLibrarySeriesGroup group,
    double columnWidth, {
    required bool compact,
  }) {
    final measured = _masonry.resolveMeasuredHeight(
      _PromptLibraryMasonryTracker.seriesItemKey(group),
      _PromptLibraryMasonryTracker.seriesContentSignature(group),
      columnWidth,
    );
    if (measured != null) return measured;
    final hasPreview = group.previewImagePaths.any(
      (p) => !PromptImageProbe.isKnownMissing(p),
    );
    final textHeight = compact ? 116.0 : 112.0;
    return hasPreview ? (columnWidth * 0.75 + textHeight) : textHeight;
  }

  double _estimateCardHeight(
    PromptComboEntry entry,
    double columnWidth, {
    required bool compact,
    required int linkedCount,
  }) {
    final measured = _masonry.resolveMeasuredHeight(
      _PromptLibraryMasonryTracker.comboItemKey(entry),
      _PromptLibraryMasonryTracker.comboContentSignature(entry, linkedCount),
      columnWidth,
    );
    if (measured != null) return measured;
    final path = entry.previewImagePath?.trim();
    final refBonus =
        (entry.hasReferenceGuides || entry.hasSeries || entry.hasLinkedEntries)
        ? 22.0
        : 0.0;
    final textSectionHeight = (compact ? 108.0 : 96.0) + refBonus;
    if (path == null || path.isEmpty || PromptImageProbe.isKnownMissing(path)) {
      return textSectionHeight;
    }
    final ratio = (PromptImageProbe.getCachedAspectRatio(path) ?? 1.0).clamp(
      0.45,
      2.2,
    );
    return columnWidth / ratio + textSectionHeight;
  }

  Widget _buildInboxMasonryGallery(List<PromptInboxItem> items) {
    return _PromptLibraryVirtualizedMasonry<PromptInboxItem>(
      items: items,
      layoutCache: _masonry.inboxLayoutCache,
      tracker: _masonry,
      scrollController: _gridScrollController,
      isMounted: () => mounted,
      resolveColumnCount: _resolveColumnCount,
      itemKeyOf: _PromptLibraryMasonryTracker.inboxItemKey,
      itemSignatureOf: _PromptLibraryMasonryTracker.inboxContentSignature,
      estimateHeight: (item, columnWidth, compact) =>
          _estimateInboxCardHeight(item, columnWidth, compact: compact),
      itemBuilder: (item, isCompactCard, loadImage) {
        return RepaintBoundary(
          child: PromptInboxCard(
            item: item,
            compact: isCompactCard,
            loadImage: loadImage,
            onInspect: () => _inspectInboxItem(item),
            onOrganizeWithAgent: () => _askAgentToOrganizeInbox(item: item),
            onManualConvert: () => _manualConvertInboxItem(item),
            onDelete: () => _deleteInboxItem(item),
          ),
        );
      },
    );
  }

  double _estimateInboxCardHeight(
    PromptInboxItem item,
    double columnWidth, {
    required bool compact,
  }) {
    final measured = _masonry.resolveMeasuredHeight(
      _PromptLibraryMasonryTracker.inboxItemKey(item),
      _PromptLibraryMasonryTracker.inboxContentSignature(item),
      columnWidth,
    );
    if (measured != null) return measured;
    final path = item.imagePath?.trim();
    final charBonus = item.hasCharacters ? 20.0 : 0.0;
    final textSectionHeight = (compact ? 112.0 : 104.0) + charBonus;
    if (path == null || path.isEmpty || PromptImageProbe.isKnownMissing(path)) {
      return textSectionHeight;
    }
    final ratio = (PromptImageProbe.getCachedAspectRatio(path) ?? 1.0).clamp(
      0.45,
      2.2,
    );
    return columnWidth / ratio + textSectionHeight;
  }

  Widget _buildInboxEmptyState(BuildContext context, bool isCompletelyEmpty) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.inbox_outlined,
      title: isCompletelyEmpty
          ? l10n.libraryInboxEmptyTitle
          : l10n.libraryNoMatchingTitle,
      description: isCompletelyEmpty
          ? l10n.libraryInboxEmptyDescription
          : l10n.libraryNoMatchingDescription,
      actionLabel: isCompletelyEmpty ? null : l10n.libraryResetFilter,
      actionIcon: isCompletelyEmpty ? null : Icons.refresh,
      onActionPressed: isCompletelyEmpty
          ? null
          : () {
              _mutateState(_searchController.clear);
            },
    );
  }

  Widget _buildEmptyState(BuildContext context, bool isCompletelyEmpty) {
    final l10n = context.l10n;
    return AppEmptyState(
      icon: Icons.collections_bookmark_outlined,
      title: isCompletelyEmpty
          ? l10n.libraryEmptyTitle
          : l10n.libraryNoMatchingTitle,
      description: isCompletelyEmpty
          ? l10n.libraryEmptyDescription
          : l10n.libraryNoMatchingDescription,
      actionLabel: isCompletelyEmpty
          ? l10n.libraryNewCombo
          : l10n.libraryResetFilter,
      actionIcon: isCompletelyEmpty ? Icons.add : Icons.refresh,
      onActionPressed: () {
        if (isCompletelyEmpty) {
          PromptComboEditDialog.show(context, viewModel: widget.viewModel);
        } else {
          _mutateState(() {
            _searchController.clear();
            _selectedCategory = '全部';
            _activeSeriesFilter = null;
          });
        }
      },
    );
  }
}

/// 主画廊与待整理区共用的贪心分列 + 视口窗口虚拟化瀑布流组件
class _PromptLibraryVirtualizedMasonry<T> extends StatelessWidget {
  final List<T> items;
  final _MasonryLayoutCache<T> layoutCache;
  final _PromptLibraryMasonryTracker tracker;
  final ScrollController scrollController;
  final bool Function() isMounted;
  final int Function(double usableWidth, {required bool isNarrow})
  resolveColumnCount;
  final String Function(T item) itemKeyOf;
  final int Function(T item) itemSignatureOf;
  final double Function(T item, double columnWidth, bool compact)
  estimateHeight;
  final Widget Function(T item, bool compact, bool loadImage) itemBuilder;

  const _PromptLibraryVirtualizedMasonry({
    required this.items,
    required this.layoutCache,
    required this.tracker,
    required this.scrollController,
    required this.isMounted,
    required this.resolveColumnCount,
    required this.itemKeyOf,
    required this.itemSignatureOf,
    required this.estimateHeight,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final useVirtualization =
        items.length > _PromptLibraryMasonryTracker.kVirtualizeThreshold;
    tracker.isVirtualizationActive = useVirtualization;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = resolveColumnCount(usableWidth, isNarrow: isNarrow);
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;
        tracker.syncMeasuredColumnWidth(columnWidth);

        final padding = EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20);
        if (!useVirtualization) {
          final columns = tracker.layoutMasonrySlots<T>(
            cache: layoutCache,
            items: items,
            columnCount: columnCount,
            columnWidth: columnWidth,
            spacing: spacing,
            compact: isCompactCard,
            estimateHeight: estimateHeight,
          );
          return SingleChildScrollView(
            controller: scrollController,
            padding: padding,
            child: _PromptLibraryStaticMasonryRow<T>(
              columns: columns,
              spacing: spacing,
              isCompactCard: isCompactCard,
              itemKeyOf: itemKeyOf,
              itemBuilder: itemBuilder,
            ),
          );
        }

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;
        return SingleChildScrollView(
          controller: scrollController,
          padding: padding,
          child: ListenableBuilder(
            listenable: tracker.virtualizedGridListenable,
            builder: (context, _) {
              final columns = tracker.layoutMasonrySlots<T>(
                cache: layoutCache,
                items: items,
                columnCount: columnCount,
                columnWidth: columnWidth,
                spacing: spacing,
                compact: isCompactCard,
                estimateHeight: estimateHeight,
              );
              return _PromptLibraryVirtualizedMasonryRow<T>(
                columns: columns,
                spacing: spacing,
                columnWidth: columnWidth,
                viewportHeight: viewportH,
                isCompactCard: isCompactCard,
                scrollController: scrollController,
                tracker: tracker,
                isMounted: isMounted,
                itemKeyOf: itemKeyOf,
                itemSignatureOf: itemSignatureOf,
                itemBuilder: itemBuilder,
              );
            },
          ),
        );
      },
    );
  }
}

/// 小词库直出瀑布流多列行 (零虚拟化开销)
class _PromptLibraryStaticMasonryRow<T> extends StatelessWidget {
  final List<List<_MasonrySlot<T>>> columns;
  final double spacing;
  final bool isCompactCard;
  final String Function(T item) itemKeyOf;
  final Widget Function(T item, bool compact, bool loadImage) itemBuilder;

  const _PromptLibraryStaticMasonryRow({
    required this.columns,
    required this.spacing,
    required this.isCompactCard,
    required this.itemKeyOf,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < columns.length; c++) ...[
          if (c > 0) SizedBox(width: spacing),
          Expanded(
            child: columns[c].isEmpty
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < columns[c].length; i++) ...[
                        if (i > 0) SizedBox(height: spacing),
                        KeyedSubtree(
                          key: ValueKey<String>(itemKeyOf(columns[c][i].item)),
                          child: itemBuilder(
                            columns[c][i].item,
                            isCompactCard,
                            true,
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

/// 大词库窗口虚拟化瀑布流多列行
class _PromptLibraryVirtualizedMasonryRow<T> extends StatelessWidget {
  final List<List<_MasonrySlot<T>>> columns;
  final double spacing;
  final double columnWidth;
  final double viewportHeight;
  final bool isCompactCard;
  final ScrollController scrollController;
  final _PromptLibraryMasonryTracker tracker;
  final bool Function() isMounted;
  final String Function(T item) itemKeyOf;
  final int Function(T item) itemSignatureOf;
  final Widget Function(T item, bool compact, bool loadImage) itemBuilder;

  const _PromptLibraryVirtualizedMasonryRow({
    required this.columns,
    required this.spacing,
    required this.columnWidth,
    required this.viewportHeight,
    required this.isCompactCard,
    required this.scrollController,
    required this.tracker,
    required this.isMounted,
    required this.itemKeyOf,
    required this.itemSignatureOf,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveBucket = scrollController.hasClients
        ? (scrollController.offset / 320.0).floor()
        : tracker.scrollBucket.value;
    final approxOffset = effectiveBucket * 320.0;
    final visibleTop = approxOffset - 900.0;
    final visibleBottom = approxOffset + viewportHeight + 900.0;
    final renderTop = approxOffset - 1200.0;
    final renderBottom = approxOffset + viewportHeight + 1200.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < columns.length; c++) ...[
          if (c > 0) SizedBox(width: spacing),
          Expanded(
            child: _PromptLibraryVirtualizedMasonryColumn<T>(
              column: columns[c],
              spacing: spacing,
              columnWidth: columnWidth,
              visibleTop: visibleTop,
              visibleBottom: visibleBottom,
              renderTop: renderTop,
              renderBottom: renderBottom,
              isCompactCard: isCompactCard,
              tracker: tracker,
              isMounted: isMounted,
              itemKeyOf: itemKeyOf,
              itemSignatureOf: itemSignatureOf,
              itemBuilder: itemBuilder,
            ),
          ),
        ],
      ],
    );
  }
}

/// 单列窗口虚拟化瀑布流容器
class _PromptLibraryVirtualizedMasonryColumn<T> extends StatelessWidget {
  final List<_MasonrySlot<T>> column;
  final double spacing;
  final double columnWidth;
  final double visibleTop;
  final double visibleBottom;
  final double renderTop;
  final double renderBottom;
  final bool isCompactCard;
  final _PromptLibraryMasonryTracker tracker;
  final bool Function() isMounted;
  final String Function(T item) itemKeyOf;
  final int Function(T item) itemSignatureOf;
  final Widget Function(T item, bool compact, bool loadImage) itemBuilder;

  const _PromptLibraryVirtualizedMasonryColumn({
    required this.column,
    required this.spacing,
    required this.columnWidth,
    required this.visibleTop,
    required this.visibleBottom,
    required this.renderTop,
    required this.renderBottom,
    required this.isCompactCard,
    required this.tracker,
    required this.isMounted,
    required this.itemKeyOf,
    required this.itemSignatureOf,
    required this.itemBuilder,
  });

  @override
  Widget build(BuildContext context) {
    if (column.isEmpty) return const SizedBox.shrink();
    final totalH = column.last.bottomY;
    var firstIdx = 0;
    while (firstIdx < column.length && column[firstIdx].bottomY < renderTop) {
      firstIdx++;
    }
    var lastIdx = column.length - 1;
    while (lastIdx >= firstIdx && column[lastIdx].topY > renderBottom) {
      lastIdx--;
    }
    if (firstIdx > lastIdx) {
      return SizedBox(height: totalH);
    }
    final topSpacer = firstIdx > 0 ? column[firstIdx].topY : 0.0;
    final bottomSpacer = lastIdx < column.length - 1
        ? (totalH - column[lastIdx].bottomY).clamp(0.0, double.infinity)
        : 0.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (topSpacer > 0) SizedBox(height: topSpacer),
        for (var i = firstIdx; i <= lastIdx; i++) ...[
          if (i > firstIdx) SizedBox(height: spacing),
          _buildMeasuredSlot(column[i]),
        ],
        if (bottomSpacer > 0) SizedBox(height: bottomSpacer),
      ],
    );
  }

  Widget _buildMeasuredSlot(_MasonrySlot<T> slot) {
    final loadImage = slot.bottomY >= visibleTop && slot.topY <= visibleBottom;
    final itemKey = itemKeyOf(slot.item);
    final contentSignature = itemSignatureOf(slot.item);
    final slotHeight = slot.bottomY - slot.topY;
    return _MeasuredHeightReporter(
      key: ValueKey<String>(itemKey),
      itemKey: itemKey,
      contentSignature: contentSignature,
      onHeightChanged: (height) => tracker.recordMeasuredCardHeight(
        itemKey,
        contentSignature,
        columnWidth,
        height,
        currentSlotHeight: slotHeight,
        isMounted: isMounted,
      ),
      child: itemBuilder(slot.item, isCompactCard, loadImage),
    );
  }
}

class _GalleryCardItem {
  final PromptComboEntry? entry;
  final PromptLibrarySeriesGroup? series;

  const _GalleryCardItem.entry(PromptComboEntry this.entry) : series = null;
  const _GalleryCardItem.series(PromptLibrarySeriesGroup this.series)
    : entry = null;

  bool get isSeries => series != null;
}

class _MasonrySlot<T> {
  final T item;
  final double topY;
  final double bottomY;

  const _MasonrySlot({
    required this.item,
    required this.topY,
    required this.bottomY,
  });
}

class _MeasuredCardHeightEntry {
  final double height;
  final int contentSignature;

  const _MeasuredCardHeightEntry({
    required this.height,
    required this.contentSignature,
  });
}

class _MasonryLayoutCache<T> {
  List<T>? itemsRef;
  int itemCount = -1;
  int columnCount = -1;
  double columnWidth = -1.0;
  double spacing = -1.0;
  bool compact = false;
  int heightVersion = -1;
  List<List<T>> columnItems = const [];
  List<List<_MasonrySlot<T>>> columns = const [];
}

class _MeasuredHeightReporter extends SingleChildRenderObjectWidget {
  final String itemKey;
  final int contentSignature;
  final ValueChanged<double> onHeightChanged;

  const _MeasuredHeightReporter({
    super.key,
    required this.itemKey,
    required this.contentSignature,
    required this.onHeightChanged,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMeasuredHeightReporter(
      itemKey: itemKey,
      contentSignature: contentSignature,
      onHeightChanged: onHeightChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMeasuredHeightReporter renderObject,
  ) {
    if (renderObject.itemKey != itemKey ||
        renderObject.contentSignature != contentSignature) {
      renderObject.itemKey = itemKey;
      renderObject.contentSignature = contentSignature;
      renderObject.resetReportedHeight();
    }
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderMeasuredHeightReporter extends RenderProxyBox {
  static const double _kLocalReportThreshold = 1.5;

  String itemKey;
  int contentSignature;
  ValueChanged<double> onHeightChanged;
  double? _lastReportedHeight;

  _RenderMeasuredHeightReporter({
    required this.itemKey,
    required this.contentSignature,
    required this.onHeightChanged,
  });

  void resetReportedHeight() {
    _lastReportedHeight = null;
  }

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (!height.isFinite || height <= 0) return;
    final previous = _lastReportedHeight;
    if (previous == null ||
        (height - previous).abs() >= _kLocalReportThreshold) {
      _lastReportedHeight = height;
      onHeightChanged(height);
    }
  }
}
