part of '../prompt_library_view.dart';

/// 词库瀑布流画廊、待整理区瀑布流与空状态视图分部
extension _PromptLibraryGalleries on _PromptLibraryViewState {
  /// 超过该阈值时启用每列窗口虚拟化（小词库直出确保零高度跳动与轻量查找）
  static const int _kMasonryVirtualizeThreshold = 40;
  static const double _kMeasuredHeightDeltaThreshold = 2.0;
  static const double _kColumnWidthTolerance = 1.0;

  static List<PromptComboEntry> _resolveLinkedFromMap(
    PromptComboEntry target,
    Map<String, PromptComboEntry> byId,
  ) {
    if (target.linkedEntryIds.isEmpty || byId.isEmpty) return const [];
    final result = <PromptComboEntry>[];
    final seen = <String>{target.id};
    for (final id in target.linkedEntryIds) {
      final found = byId[id];
      if (found != null && seen.add(found.id)) {
        result.add(found);
      }
    }
    return result;
  }

  static String _seriesItemKey(PromptLibrarySeriesGroup group) =>
      'series_${group.name}';

  static String _comboItemKey(PromptComboEntry entry) => 'combo_${entry.id}';

  static String _inboxItemKey(PromptInboxItem item) => 'inbox_${item.id}';

  void _ensureGalleryDerivedData(List<PromptComboEntry> entries) {
    final sortMode = widget.viewModel.library.sortMode;
    if (identical(_cachedGalleryFilteredRef, entries) &&
        identical(_cachedGalleryEntryByIdRef, _cachedEntryById) &&
        _cachedGroupBySeries == _groupBySeries &&
        _cachedGalleryActiveSeries == _activeSeriesFilter &&
        _cachedGallerySortMode == sortMode &&
        _cachedGallerySearchQuery == _searchQuery) {
      return;
    }

    final galleryItems = _buildGalleryItems(entries);
    final linkedEntriesById = <String, List<PromptComboEntry>>{
      for (final item in galleryItems)
        if (!item.isSeries && item.entry!.linkedEntryIds.isNotEmpty)
          item.entry!.id: _resolveLinkedFromMap(item.entry!, _cachedEntryById),
    };

    _cachedGalleryFilteredRef = entries;
    _cachedGalleryEntryByIdRef = _cachedEntryById;
    _cachedGroupBySeries = _groupBySeries;
    _cachedGalleryActiveSeries = _activeSeriesFilter;
    _cachedGallerySortMode = sortMode;
    _cachedGallerySearchQuery = _searchQuery;
    _cachedGalleryItems = galleryItems;
    _cachedLinkedEntriesById = linkedEntriesById;
  }

  void _syncMeasuredColumnWidth(double columnWidth) {
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() >= _kColumnWidthTolerance) {
      _measuredCardHeights.clear();
    }
    _measuredColumnWidth = columnWidth;
  }

  double? _resolveMeasuredHeight(String itemKey, double columnWidth) {
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() < _kColumnWidthTolerance) {
      return _measuredCardHeights[itemKey];
    }
    return null;
  }

  void _scheduleMasonryRelayout() {
    if (_masonryRelayoutScheduled || !mounted) return;
    _masonryRelayoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _masonryRelayoutScheduled = false;
      if (!mounted) return;
      _mutateState(() {});
    });
  }

  void _recordMeasuredCardHeight(
    String itemKey,
    double columnWidth,
    double height,
  ) {
    if (!height.isFinite || height <= 0) return;
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() >= _kColumnWidthTolerance) {
      return;
    }
    final previous = _measuredCardHeights[itemKey];
    if (previous != null &&
        (previous - height).abs() < _kMeasuredHeightDeltaThreshold) {
      return;
    }
    _measuredCardHeights[itemKey] = height;
    _masonryHeightVersion++;
    _scheduleMasonryRelayout();
  }

  void _handlePreviewAspectRatioResolved(String itemKey) {
    _measuredCardHeights.remove(itemKey);
    _masonryHeightVersion++;
    _scheduleMasonryRelayout();
  }

  List<List<_MasonrySlot<T>>> _layoutMasonrySlots<T>({
    required _MasonryLayoutCache<T> cache,
    required List<T> items,
    required int columnCount,
    required double columnWidth,
    required double spacing,
    required bool compact,
    required double Function(T item, double columnWidth, bool compact)
    estimateHeight,
  }) {
    if (identical(cache.itemsRef, items) &&
        cache.itemCount == items.length &&
        cache.columnCount == columnCount &&
        (cache.columnWidth - columnWidth).abs() < 0.01 &&
        (cache.spacing - spacing).abs() < 0.01 &&
        cache.compact == compact &&
        cache.heightVersion == _masonryHeightVersion) {
      return cache.columns;
    }

    final columns = List.generate(
      columnCount,
      (_) => <_MasonrySlot<T>>[],
      growable: false,
    );
    final colHeights = List<double>.filled(columnCount, 0.0);

    for (final item in items) {
      var targetCol = 0;
      for (var c = 1; c < columnCount; c++) {
        if (colHeights[c] < colHeights[targetCol]) {
          targetCol = c;
        }
      }
      final topY = colHeights[targetCol];
      final estHeight = estimateHeight(item, columnWidth, compact);
      columns[targetCol].add(
        _MasonrySlot<T>(item: item, topY: topY, bottomY: topY + estHeight),
      );
      colHeights[targetCol] = topY + estHeight + spacing;
    }

    cache.itemsRef = items;
    cache.itemCount = items.length;
    cache.columnCount = columnCount;
    cache.columnWidth = columnWidth;
    cache.spacing = spacing;
    cache.compact = compact;
    cache.heightVersion = _masonryHeightVersion;
    cache.columns = columns;
    return columns;
  }

  /// 主画廊与待整理区共用的贪心分列 + 视口窗口虚拟化瀑布流骨架
  Widget _buildVirtualizedMasonry<T>({
    required List<T> items,
    required _MasonryLayoutCache<T> layoutCache,
    required String Function(T item) itemKeyOf,
    required double Function(T item, double columnWidth, bool compact)
    estimateHeight,
    required Widget Function(T item, bool compact, bool loadImage) itemBuilder,
  }) {
    final useVirtualization = items.length > _kMasonryVirtualizeThreshold;
    _isVirtualizationActive = useVirtualization;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = _resolveColumnCount(
          usableWidth,
          isNarrow: isNarrow,
        );
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;

        _syncMeasuredColumnWidth(columnWidth);

        final columns = _layoutMasonrySlots<T>(
          cache: layoutCache,
          items: items,
          columnCount: columnCount,
          columnWidth: columnWidth,
          spacing: spacing,
          compact: isCompactCard,
          estimateHeight: estimateHeight,
        );

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;

        Widget wrapMeasuredSlot(_MasonrySlot<T> slot, bool loadImage) {
          final itemKey = itemKeyOf(slot.item);
          return _MeasuredHeightReporter(
            key: ValueKey<String>(itemKey),
            itemKey: itemKey,
            onHeightChanged: (height) =>
                _recordMeasuredCardHeight(itemKey, columnWidth, height),
            child: itemBuilder(slot.item, isCompactCard, loadImage),
          );
        }

        Widget buildNonVirtualizedGrid() {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columnCount; c++) ...[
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
                              wrapMeasuredSlot(columns[c][i], true),
                            ],
                          ],
                        ),
                ),
              ],
            ],
          );
        }

        Widget buildVirtualizedGrid(int bucket) {
          final effectiveBucket = _gridScrollController.hasClients
              ? (_gridScrollController.offset / 320.0).floor()
              : bucket;
          final approxOffset = effectiveBucket * 320.0;
          final visibleTop = approxOffset - 900.0;
          final visibleBottom = approxOffset + viewportH + 900.0;
          final renderTop = approxOffset - 1200.0;
          final renderBottom = approxOffset + viewportH + 1200.0;

          Widget buildSlot(_MasonrySlot<T> slot) {
            final loadImage =
                slot.bottomY >= visibleTop && slot.topY <= visibleBottom;
            return wrapMeasuredSlot(slot, loadImage);
          }

          Widget buildColumn(List<_MasonrySlot<T>> col) {
            if (col.isEmpty) return const SizedBox.shrink();
            final totalH = col.last.bottomY;
            var firstIdx = 0;
            while (firstIdx < col.length && col[firstIdx].bottomY < renderTop) {
              firstIdx++;
            }
            var lastIdx = col.length - 1;
            while (lastIdx >= firstIdx && col[lastIdx].topY > renderBottom) {
              lastIdx--;
            }
            if (firstIdx > lastIdx) {
              return SizedBox(height: totalH);
            }
            final topSpacer = firstIdx > 0 ? col[firstIdx].topY : 0.0;
            final bottomSpacer = lastIdx < col.length - 1
                ? (totalH - col[lastIdx].bottomY).clamp(0.0, double.infinity)
                : 0.0;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (topSpacer > 0) SizedBox(height: topSpacer),
                for (var i = firstIdx; i <= lastIdx; i++) ...[
                  if (i > firstIdx) SizedBox(height: spacing),
                  buildSlot(col[i]),
                ],
                if (bottomSpacer > 0) SizedBox(height: bottomSpacer),
              ],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var c = 0; c < columnCount; c++) ...[
                if (c > 0) SizedBox(width: spacing),
                Expanded(child: buildColumn(columns[c])),
              ],
            ],
          );
        }

        return SingleChildScrollView(
          controller: _gridScrollController,
          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20),
          child: useVirtualization
              ? ValueListenableBuilder<int>(
                  valueListenable: _scrollBucket,
                  builder: (context, bucket, _) => buildVirtualizedGrid(bucket),
                )
              : buildNonVirtualizedGrid(),
        );
      },
    );
  }

  Widget _buildMasonryGallery(List<PromptComboEntry> entries) {
    _ensureGalleryDerivedData(entries);
    final galleryItems = _cachedGalleryItems;
    final linkedEntriesById = _cachedLinkedEntriesById;

    return _buildVirtualizedMasonry<_GalleryCardItem>(
      items: galleryItems,
      layoutCache: _galleryLayoutCache,
      itemKeyOf: (item) => item.isSeries
          ? _seriesItemKey(item.series!)
          : _comboItemKey(item.entry!),
      estimateHeight: (item, columnWidth, compact) => item.isSeries
          ? _estimateSeriesCardHeight(
              item.series!,
              columnWidth,
              compact: compact,
            )
          : _estimateCardHeight(item.entry!, columnWidth, compact: compact),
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
        final itemKey = _comboItemKey(entry);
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
            onPreviewAspectRatioResolved: (_) =>
                _handlePreviewAspectRatioResolved(itemKey),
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
    final measured = _resolveMeasuredHeight(_seriesItemKey(group), columnWidth);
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
  }) {
    final measured = _resolveMeasuredHeight(_comboItemKey(entry), columnWidth);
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
    return _buildVirtualizedMasonry<PromptInboxItem>(
      items: items,
      layoutCache: _inboxLayoutCache,
      itemKeyOf: _inboxItemKey,
      estimateHeight: (item, columnWidth, compact) =>
          _estimateInboxCardHeight(item, columnWidth, compact: compact),
      itemBuilder: (item, isCompactCard, loadImage) {
        final itemKey = _inboxItemKey(item);
        return RepaintBoundary(
          child: PromptInboxCard(
            item: item,
            compact: isCompactCard,
            loadImage: loadImage,
            onPreviewAspectRatioResolved: (_) =>
                _handlePreviewAspectRatioResolved(itemKey),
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
    final measured = _resolveMeasuredHeight(_inboxItemKey(item), columnWidth);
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
              _mutateState(() {
                _searchController.clear();
              });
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

class _MasonryLayoutCache<T> {
  List<T>? itemsRef;
  int itemCount = -1;
  int columnCount = -1;
  double columnWidth = -1.0;
  double spacing = -1.0;
  bool compact = false;
  int heightVersion = -1;
  List<List<_MasonrySlot<T>>> columns = const [];
}

class _MeasuredHeightReporter extends SingleChildRenderObjectWidget {
  final String itemKey;
  final ValueChanged<double> onHeightChanged;

  const _MeasuredHeightReporter({
    super.key,
    required this.itemKey,
    required this.onHeightChanged,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMeasuredHeightReporter(
      itemKey: itemKey,
      onHeightChanged: onHeightChanged,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderMeasuredHeightReporter renderObject,
  ) {
    if (renderObject.itemKey != itemKey) {
      renderObject.itemKey = itemKey;
      renderObject.resetReportedHeight();
    }
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _RenderMeasuredHeightReporter extends RenderProxyBox {
  static const double _kLocalReportThreshold = 1.5;

  String itemKey;
  ValueChanged<double> onHeightChanged;
  double? _lastReportedHeight;

  _RenderMeasuredHeightReporter({
    required this.itemKey,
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
