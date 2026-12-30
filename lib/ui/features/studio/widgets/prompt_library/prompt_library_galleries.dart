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

  static int _seriesContentSignature(PromptLibrarySeriesGroup group) =>
      Object.hash(
        group.name,
        group.count,
        group.previewImagePaths.length,
        Object.hashAll(group.previewImagePaths.take(4)),
        Object.hashAll(group.entries.take(5).map((e) => e.title)),
        Object.hashAll(group.categories.take(3)),
      );

  static int _comboContentSignature(PromptComboEntry entry, int linkedCount) =>
      Object.hash(
        entry.updatedAt.microsecondsSinceEpoch,
        entry.title,
        entry.category,
        entry.series,
        entry.prompt,
        entry.negativePrompt,
        entry.prefixPrompt,
        entry.suffixPrompt,
        entry.styleParams,
        entry.previewImagePath,
        entry.characterPrompts.length,
        linkedCount,
        entry.preciseReferences.length,
        entry.vibeReferences.length,
        entry.tags.length,
      );

  static int _inboxContentSignature(PromptInboxItem item) => Object.hash(
    item.updatedAt.microsecondsSinceEpoch,
    item.prompt,
    item.negativePrompt,
    item.imagePath,
    item.note,
    item.characterPrompts.length,
  );

  void _pruneDeletedComboMeasuredHeights() {
    if (_measuredCardHeights.isEmpty) return;
    _measuredCardHeights.removeWhere((key, _) {
      if (!key.startsWith('combo_')) return false;
      final id = key.substring(6);
      return !_cachedEntryById.containsKey(id);
    });
  }

  void _pruneGalleryMeasuredHeights(
    List<_GalleryCardItem> galleryItems,
    Map<String, List<PromptComboEntry>> linkedEntriesById,
  ) {
    if (_measuredCardHeights.isEmpty) return;
    final liveSeriesSignatures = <String, int>{};
    final liveComboSignatures = <String, int>{};
    for (final item in galleryItems) {
      if (item.isSeries) {
        final group = item.series!;
        liveSeriesSignatures[_seriesItemKey(group)] = _seriesContentSignature(
          group,
        );
      } else {
        final entry = item.entry!;
        final linkedCount = linkedEntriesById[entry.id]?.length ?? 0;
        liveComboSignatures[_comboItemKey(entry)] = _comboContentSignature(
          entry,
          linkedCount,
        );
      }
    }
    _measuredCardHeights.removeWhere((key, cached) {
      if (key.startsWith('series_')) {
        final sig = liveSeriesSignatures[key];
        return sig == null || sig != cached.contentSignature;
      }
      if (key.startsWith('combo_')) {
        final sig = liveComboSignatures[key];
        return sig != null && sig != cached.contentSignature;
      }
      return false;
    });
  }

  void _pruneInboxMeasuredHeights(List<PromptInboxItem> allInboxItems) {
    if (_measuredCardHeights.isEmpty) return;
    final liveSignatures = <String, int>{
      for (final item in allInboxItems)
        _inboxItemKey(item): _inboxContentSignature(item),
    };
    _measuredCardHeights.removeWhere((key, cached) {
      if (!key.startsWith('inbox_')) return false;
      final sig = liveSignatures[key];
      return sig == null || sig != cached.contentSignature;
    });
  }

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
    _pruneGalleryMeasuredHeights(galleryItems, linkedEntriesById);
  }

  void _syncMeasuredColumnWidth(double columnWidth) {
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() >= _kColumnWidthTolerance) {
      _measuredCardHeights.clear();
    }
    _measuredColumnWidth = columnWidth;
  }

  double? _resolveMeasuredHeight(
    String itemKey,
    int contentSignature,
    double columnWidth,
  ) {
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() < _kColumnWidthTolerance) {
      final cached = _measuredCardHeights[itemKey];
      if (cached != null && cached.contentSignature == contentSignature) {
        return cached.height;
      }
    }
    return null;
  }

  void _scheduleMasonryRelayout() {
    if (_masonryRelayoutScheduled || !mounted || !_isVirtualizationActive) {
      return;
    }
    _masonryRelayoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _masonryRelayoutScheduled = false;
      if (!mounted || !_isVirtualizationActive) return;
      _masonryHeightVersion.value++;
    });
  }

  void _recordMeasuredCardHeight(
    String itemKey,
    int contentSignature,
    double columnWidth,
    double height, {
    required double currentSlotHeight,
  }) {
    if (!_isVirtualizationActive) return;
    if (!height.isFinite || height <= 0) return;
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() >= _kColumnWidthTolerance) {
      return;
    }
    final previous = _measuredCardHeights[itemKey];
    final baseline =
        (previous != null && previous.contentSignature == contentSignature)
        ? previous.height
        : currentSlotHeight;
    _measuredCardHeights[itemKey] = _MeasuredCardHeightEntry(
      height: height,
      contentSignature: contentSignature,
    );
    if ((baseline - height).abs() < _kMeasuredHeightDeltaThreshold) {
      return;
    }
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
    final currentHeightVersion = _masonryHeightVersion.value;
    final structureMatches =
        identical(cache.itemsRef, items) &&
        cache.itemCount == items.length &&
        cache.columnCount == columnCount &&
        (cache.columnWidth - columnWidth).abs() < 0.01 &&
        (cache.spacing - spacing).abs() < 0.01 &&
        cache.compact == compact;

    if (structureMatches && cache.heightVersion == currentHeightVersion) {
      return cache.columns;
    }

    // 仅实测高度变化时锁定既有列归属，只重算每列内部纵向 topY/bottomY 偏移，避免卡片跨列跳动
    if (structureMatches) {
      final updatedColumns = List.generate(columnCount, (c) {
        final colItems = cache.columnItems[c];
        final slots = <_MasonrySlot<T>>[];
        var y = 0.0;
        for (final item in colItems) {
          final h = estimateHeight(item, columnWidth, compact);
          slots.add(_MasonrySlot<T>(item: item, topY: y, bottomY: y + h));
          y += h + spacing;
        }
        return slots;
      }, growable: false);
      cache.heightVersion = currentHeightVersion;
      cache.columns = updatedColumns;
      return updatedColumns;
    }

    final columnItems = List.generate(
      columnCount,
      (_) => <T>[],
      growable: false,
    );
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
      columnItems[targetCol].add(item);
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
    cache.heightVersion = currentHeightVersion;
    cache.columnItems = columnItems;
    cache.columns = columns;
    return columns;
  }

  /// 主画廊与待整理区共用的贪心分列 + 视口窗口虚拟化瀑布流骨架
  Widget _buildVirtualizedMasonry<T>({
    required List<T> items,
    required _MasonryLayoutCache<T> layoutCache,
    required String Function(T item) itemKeyOf,
    required int Function(T item) itemSignatureOf,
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
        final galleryPadding = EdgeInsets.fromLTRB(
          hPad,
          widget.topHeaderInset > 0
              ? AppEdgeScrim.heightXs
              : (widget.compact ? AppSpacing.xs : AppSpacing.xxs),
          hPad,
          isNarrow ? 14 : AppSpacing.xl,
        );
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

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;

        if (!useVirtualization) {
          final columns = _layoutMasonrySlots<T>(
            cache: layoutCache,
            items: items,
            columnCount: columnCount,
            columnWidth: columnWidth,
            spacing: spacing,
            compact: isCompactCard,
            estimateHeight: estimateHeight,
          );
          return SingleChildScrollView(
            controller: _gridScrollController,
            padding: galleryPadding,
            child: Row(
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
                                KeyedSubtree(
                                  key: ValueKey<String>(
                                    itemKeyOf(columns[c][i].item),
                                  ),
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
            ),
          );
        }

        Widget wrapMeasuredSlot(_MasonrySlot<T> slot, bool loadImage) {
          final itemKey = itemKeyOf(slot.item);
          final contentSignature = itemSignatureOf(slot.item);
          final slotHeight = slot.bottomY - slot.topY;
          return _MeasuredHeightReporter(
            key: ValueKey<String>(itemKey),
            itemKey: itemKey,
            contentSignature: contentSignature,
            onHeightChanged: (height) => _recordMeasuredCardHeight(
              itemKey,
              contentSignature,
              columnWidth,
              height,
              currentSlotHeight: slotHeight,
            ),
            child: itemBuilder(slot.item, isCompactCard, loadImage),
          );
        }

        Widget buildVirtualizedGrid(
          List<List<_MasonrySlot<T>>> columns,
          int bucket,
        ) {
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
          padding: galleryPadding,
          child: ListenableBuilder(
            listenable: _virtualizedGridListenable,
            builder: (context, _) {
              final columns = _layoutMasonrySlots<T>(
                cache: layoutCache,
                items: items,
                columnCount: columnCount,
                columnWidth: columnWidth,
                spacing: spacing,
                compact: isCompactCard,
                estimateHeight: estimateHeight,
              );
              return buildVirtualizedGrid(columns, _scrollBucket.value);
            },
          ),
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
      itemSignatureOf: (item) => item.isSeries
          ? _seriesContentSignature(item.series!)
          : _comboContentSignature(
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
              unawaited(
                PromptComboEditDialog.show(
                  context,
                  viewModel: widget.viewModel,
                  initialEntry: linked,
                ),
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
            onSelectiveApply: (entry.hasReferenceGuides || entry.hasStyleParams)
                ? () => _handleSelectiveApply(entry)
                : null,
            onAddCharacterSelective:
                entry.isCharacter && entry.hasReferenceGuides
                ? () => _handleSelectiveApply(entry, initialAsCharacter: true)
                : null,
            onApplyStyleParamsOnly: entry.hasStyleParams
                ? () => _applyStyleParamsOnly(entry)
                : null,
            onApplyPreciseRefsOnly: entry.hasPreciseReferences
                ? () => _applyReferencesOnly(entry, precise: true, vibe: false)
                : null,
            onApplyVibesOnly: entry.hasVibeReferences
                ? () => _applyReferencesOnly(entry, precise: false, vibe: true)
                : null,
            onSendToAgent: () => _sendComboToAgent(entry),
            onEdit: () {
              unawaited(
                PromptComboEditDialog.show(
                  context,
                  viewModel: widget.viewModel,
                  initialEntry: entry,
                ),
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
    final measured = _resolveMeasuredHeight(
      _seriesItemKey(group),
      _seriesContentSignature(group),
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
    final measured = _resolveMeasuredHeight(
      _comboItemKey(entry),
      _comboContentSignature(entry, linkedCount),
      columnWidth,
    );
    if (measured != null) return measured;
    final path = entry.previewImagePath?.trim();
    final refBonus =
        (entry.hasReferenceGuides ||
            entry.hasStyleParams ||
            entry.hasSeries ||
            entry.hasLinkedEntries)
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
      itemSignatureOf: _inboxContentSignature,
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
    final measured = _resolveMeasuredHeight(
      _inboxItemKey(item),
      _inboxContentSignature(item),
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
              _mutateState(() {
                _searchController.clear();
                _clearSearchQueryState();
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
          unawaited(
            PromptComboEditDialog.show(context, viewModel: widget.viewModel),
          );
        } else {
          _mutateState(() {
            _searchController.clear();
            _clearSearchQueryState();
            _selectedCategory = PromptComboCategories.allSentinel;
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
