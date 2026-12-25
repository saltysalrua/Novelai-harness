part of '../prompt_library_view.dart';

/// 词库派生过滤、系列分组与待整理区检索缓存持有者 (由 [_PromptLibraryViewState] 持有)
class _PromptLibraryFilterCache {
  List<PromptComboEntry>? _sourceEntries;
  String? _categoryFilter;
  String? _queryFilter;
  String? _seriesFilter;
  PromptLibrarySortMode? _sortMode;
  List<String> categories = const [];
  Map<String, int> categoryCounts = const {};
  List<PromptComboEntry> filteredEntries = const [];
  Map<String, PromptComboEntry> entryById = const {};

  // 画廊分组与关联词条映射缓存
  List<PromptComboEntry>? _galleryFilteredRef;
  Map<String, PromptComboEntry>? _galleryEntryByIdRef;
  bool? _groupBySeries;
  String? _galleryActiveSeries;
  PromptLibrarySortMode? _gallerySortMode;
  String? _gallerySearchQuery;
  List<_GalleryCardItem> galleryItems = const [];
  Map<String, List<PromptComboEntry>> linkedEntriesById = const {};

  // 待整理区过滤缓存
  List<PromptInboxItem>? _inboxSourceRef;
  String? _inboxQuery;
  List<PromptInboxItem> _filteredInbox = const [];

  // 语义+重排防抖异步增强匹配缓存
  String? semanticMatchedQuery;
  String? semanticMatchedCategory;
  String? semanticMatchedSeries;
  List<PromptComboEntry>? semanticEntries;

  void clearSemanticMatches() {
    semanticEntries = null;
    semanticMatchedQuery = null;
  }

  void setSemanticMatches({
    required String query,
    required String category,
    required String series,
    required List<PromptComboEntry> entries,
  }) {
    semanticMatchedQuery = query;
    semanticMatchedCategory = category;
    semanticMatchedSeries = series;
    semanticEntries = entries;
    _queryFilter = null;
  }

  void ensureDerivedData(
    List<PromptComboEntry> entries, {
    required String selectedCategory,
    required String searchQuery,
    required String? activeSeriesFilter,
    required PromptLibrarySortMode sortMode,
    required StudioViewModel viewModel,
    required VoidCallback onEntriesChanged,
  }) {
    final entriesChanged = !identical(_sourceEntries, entries);
    if (entriesChanged) {
      final counts = <String, int>{'全部': entries.length};
      final catSet = <String>{'全部', ...PromptComboCategories.defaults};
      for (final entry in entries) {
        final cat = entry.category.trim();
        if (cat.isNotEmpty) {
          catSet.add(cat);
          counts[cat] = (counts[cat] ?? 0) + 1;
        }
      }
      categories = catSet.toList(growable: false);
      categoryCounts = counts;
      entryById = <String, PromptComboEntry>{
        for (final e in entries)
          if (e.id.isNotEmpty) e.id: e,
      };
      onEntriesChanged();
    }

    if (entriesChanged ||
        _categoryFilter != selectedCategory ||
        _queryFilter != searchQuery ||
        _seriesFilter != activeSeriesFilter ||
        _sortMode != sortMode) {
      final q = searchQuery.trim();
      final filterByCategory = selectedCategory != '全部';
      final filterByQuery = q.isNotEmpty;
      final filterBySeries =
          activeSeriesFilter != null && activeSeriesFilter.trim().isNotEmpty;

      List<PromptComboEntry> filtered;
      final currentCat = filterByCategory ? selectedCategory : '';
      final currentSeries = filterBySeries ? activeSeriesFilter.trim() : '';
      final hasMatchingSemantic =
          filterByQuery &&
          semanticEntries != null &&
          semanticMatchedQuery == q &&
          semanticMatchedCategory == currentCat &&
          semanticMatchedSeries == currentSeries;

      if (!filterByCategory && !filterByQuery && !filterBySeries) {
        filtered = entries;
      } else if (hasMatchingSemantic) {
        final liveById = {for (final e in entries) e.id: e};
        filtered = [
          for (final item in semanticEntries!)
            if (liveById.containsKey(item.id)) liveById[item.id]!,
        ];
      } else {
        filtered = viewModel.library
            .searchEntries(
              entries,
              query: q,
              category: currentCat,
              series: currentSeries,
            )
            .map((hit) => hit.entry)
            .toList(growable: false);
      }

      // 搜索词非空且处于默认排序时保留相关性排位；其余情况按用户选定排序方式重排
      final keepSearchRelevance =
          filterByQuery && sortMode == PromptLibrarySortMode.newest;
      filteredEntries = keepSearchRelevance
          ? filtered
          : viewModel.library.sortEntries(filtered, sortMode);

      _sourceEntries = entries;
      _categoryFilter = selectedCategory;
      _queryFilter = searchQuery;
      _seriesFilter = activeSeriesFilter;
      _sortMode = sortMode;
    }
  }

  void ensureGalleryDerivedData(
    List<PromptComboEntry> entries, {
    required bool groupBySeries,
    required String? activeSeriesFilter,
    required PromptLibrarySortMode sortMode,
    required String searchQuery,
    required List<_GalleryCardItem> Function(List<PromptComboEntry>)
    buildGalleryItems,
    required void Function(
      List<_GalleryCardItem> items,
      Map<String, List<PromptComboEntry>> linked,
    )
    onGalleryRebuilt,
  }) {
    if (identical(_galleryFilteredRef, entries) &&
        identical(_galleryEntryByIdRef, entryById) &&
        _groupBySeries == groupBySeries &&
        _galleryActiveSeries == activeSeriesFilter &&
        _gallerySortMode == sortMode &&
        _gallerySearchQuery == searchQuery) {
      return;
    }

    final nextGalleryItems = buildGalleryItems(entries);
    final nextLinked = <String, List<PromptComboEntry>>{
      for (final item in nextGalleryItems)
        if (!item.isSeries && item.entry!.linkedEntryIds.isNotEmpty)
          item.entry!.id: _resolveLinkedFromMap(item.entry!, entryById),
    };

    _galleryFilteredRef = entries;
    _galleryEntryByIdRef = entryById;
    _groupBySeries = groupBySeries;
    _galleryActiveSeries = activeSeriesFilter;
    _gallerySortMode = sortMode;
    _gallerySearchQuery = searchQuery;
    galleryItems = nextGalleryItems;
    linkedEntriesById = nextLinked;
    onGalleryRebuilt(nextGalleryItems, nextLinked);
  }

  List<PromptInboxItem> filterInboxItems(
    List<PromptInboxItem> items, {
    required String searchQuery,
    required void Function(List<PromptInboxItem>) onSourceChanged,
  }) {
    final sourceChanged = !identical(_inboxSourceRef, items);
    if (!sourceChanged && _inboxQuery == searchQuery) {
      return _filteredInbox;
    }
    if (sourceChanged) {
      onSourceChanged(items);
    }
    final q = searchQuery.toLowerCase();
    final filtered = q.isEmpty
        ? items
        : items
              .where((item) {
                if (item.prompt.toLowerCase().contains(q)) return true;
                if (item.negativePrompt.toLowerCase().contains(q)) return true;
                if (item.note?.toLowerCase().contains(q) == true) return true;
                return item.characterPrompts.any(
                  (c) =>
                      c.name.toLowerCase().contains(q) ||
                      c.prompt.toLowerCase().contains(q) ||
                      c.negativePrompt.toLowerCase().contains(q),
                );
              })
              .toList(growable: false);
    _inboxSourceRef = items;
    _inboxQuery = searchQuery;
    _filteredInbox = filtered;
    return filtered;
  }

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
}

/// 瀑布流虚拟化分列几何缓存与实测卡片高度追踪器 (由 [_PromptLibraryViewState] 持有并释放)
class _PromptLibraryMasonryTracker {
  /// 超过该阈值时启用每列窗口虚拟化（小词库直出确保零高度跳动与轻量查找）
  static const int kVirtualizeThreshold = 40;
  static const double _kMeasuredHeightDeltaThreshold = 2.0;
  static const double _kColumnWidthTolerance = 1.0;

  bool isVirtualizationActive = false;
  final _MasonryLayoutCache<_GalleryCardItem> galleryLayoutCache =
      _MasonryLayoutCache<_GalleryCardItem>();
  final _MasonryLayoutCache<PromptInboxItem> inboxLayoutCache =
      _MasonryLayoutCache<PromptInboxItem>();
  double _measuredColumnWidth = -1.0;
  final Map<String, _MeasuredCardHeightEntry> _measuredCardHeights =
      <String, _MeasuredCardHeightEntry>{};
  final ValueNotifier<int> scrollBucket = ValueNotifier<int>(0);
  final ValueNotifier<int> masonryHeightVersion = ValueNotifier<int>(0);
  late final Listenable virtualizedGridListenable = Listenable.merge([
    scrollBucket,
    masonryHeightVersion,
  ]);
  bool _relayoutScheduled = false;

  static String seriesItemKey(PromptLibrarySeriesGroup group) =>
      'series_${group.name}';

  static String comboItemKey(PromptComboEntry entry) => 'combo_${entry.id}';

  static String inboxItemKey(PromptInboxItem item) => 'inbox_${item.id}';

  static int seriesContentSignature(PromptLibrarySeriesGroup group) =>
      Object.hash(
        group.name,
        group.count,
        group.previewImagePaths.length,
        Object.hashAll(group.previewImagePaths.take(4)),
        Object.hashAll(group.entries.take(5).map((e) => e.title)),
        Object.hashAll(group.categories.take(3)),
      );

  static int comboContentSignature(PromptComboEntry entry, int linkedCount) =>
      Object.hash(
        entry.updatedAt.microsecondsSinceEpoch,
        entry.title,
        entry.category,
        entry.series,
        entry.prompt,
        entry.negativePrompt,
        entry.prefixPrompt,
        entry.suffixPrompt,
        entry.previewImagePath,
        entry.characterPrompts.length,
        linkedCount,
        entry.preciseReferences.length,
        entry.vibeReferences.length,
        entry.tags.length,
      );

  static int inboxContentSignature(PromptInboxItem item) => Object.hash(
    item.updatedAt.microsecondsSinceEpoch,
    item.prompt,
    item.negativePrompt,
    item.imagePath,
    item.note,
    item.characterPrompts.length,
  );

  void onGridScrolled(ScrollController controller) {
    if (!isVirtualizationActive || !controller.hasClients) return;
    final nextBucket = (controller.offset / 320.0).floor();
    if (nextBucket != scrollBucket.value) {
      scrollBucket.value = nextBucket;
    }
  }

  void pruneDeletedComboMeasuredHeights(
    Map<String, PromptComboEntry> entryById,
  ) {
    if (_measuredCardHeights.isEmpty) return;
    _measuredCardHeights.removeWhere((key, _) {
      if (!key.startsWith('combo_')) return false;
      final id = key.substring(6);
      return !entryById.containsKey(id);
    });
  }

  void pruneGalleryMeasuredHeights(
    List<_GalleryCardItem> galleryItems,
    Map<String, List<PromptComboEntry>> linkedEntriesById,
  ) {
    if (_measuredCardHeights.isEmpty) return;
    final liveSeriesSignatures = <String, int>{};
    final liveComboSignatures = <String, int>{};
    for (final item in galleryItems) {
      if (item.isSeries) {
        final group = item.series!;
        liveSeriesSignatures[seriesItemKey(group)] = seriesContentSignature(
          group,
        );
      } else {
        final entry = item.entry!;
        final linkedCount = linkedEntriesById[entry.id]?.length ?? 0;
        liveComboSignatures[comboItemKey(entry)] = comboContentSignature(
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

  void pruneInboxMeasuredHeights(List<PromptInboxItem> allInboxItems) {
    if (_measuredCardHeights.isEmpty) return;
    final liveSignatures = <String, int>{
      for (final item in allInboxItems)
        inboxItemKey(item): inboxContentSignature(item),
    };
    _measuredCardHeights.removeWhere((key, cached) {
      if (!key.startsWith('inbox_')) return false;
      final sig = liveSignatures[key];
      return sig == null || sig != cached.contentSignature;
    });
  }

  void syncMeasuredColumnWidth(double columnWidth) {
    if (_measuredColumnWidth >= 0 &&
        (_measuredColumnWidth - columnWidth).abs() >= _kColumnWidthTolerance) {
      _measuredCardHeights.clear();
    }
    _measuredColumnWidth = columnWidth;
  }

  double? resolveMeasuredHeight(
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

  void recordMeasuredCardHeight(
    String itemKey,
    int contentSignature,
    double columnWidth,
    double height, {
    required double currentSlotHeight,
    required bool Function() isMounted,
  }) {
    if (!isVirtualizationActive) return;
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
    if (_relayoutScheduled || !isMounted() || !isVirtualizationActive) {
      return;
    }
    _relayoutScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _relayoutScheduled = false;
      if (!isMounted() || !isVirtualizationActive) return;
      masonryHeightVersion.value++;
    });
  }

  List<List<_MasonrySlot<T>>> layoutMasonrySlots<T>({
    required _MasonryLayoutCache<T> cache,
    required List<T> items,
    required int columnCount,
    required double columnWidth,
    required double spacing,
    required bool compact,
    required double Function(T item, double columnWidth, bool compact)
    estimateHeight,
  }) {
    final currentHeightVersion = masonryHeightVersion.value;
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

  void dispose() {
    scrollBucket.dispose();
    masonryHeightVersion.dispose();
  }
}
