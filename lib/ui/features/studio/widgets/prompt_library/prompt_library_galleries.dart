part of '../prompt_library_view.dart';

/// 词库瀑布流画廊、待整理区瀑布流与空状态视图分部
extension _PromptLibraryGalleries on _PromptLibraryViewState {
  /// 超过该阈值时启用每列窗口虚拟化（小词库直出确保零高度跳动与轻量查找）
  static const int _kMasonryVirtualizeThreshold = 40;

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

  Widget _buildMasonryGallery(
    List<PromptComboEntry> entries,
    List<PromptComboEntry> allEntries,
  ) {
    final galleryItems = _buildGalleryItems(entries);
    // 单次构建 O(1) 索引表，避免每张卡片在每次滚动时重复构造 N 项 byId Map
    final entryById = <String, PromptComboEntry>{
      for (final e in allEntries)
        if (e.id.isNotEmpty) e.id: e,
    };
    final linkedEntriesById = <String, List<PromptComboEntry>>{
      for (final item in galleryItems)
        if (!item.isSeries && item.entry!.linkedEntryIds.isNotEmpty)
          item.entry!.id: _resolveLinkedFromMap(item.entry!, entryById),
    };
    final useVirtualization =
        galleryItems.length > _kMasonryVirtualizeThreshold;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = _resolveColumnCount(usableWidth, isNarrow: isNarrow);
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;

        // 按估算高度贪心分列，使瀑布流各列高度保持均衡
        final columns = List.generate(
          columnCount,
          (_) => <_MasonrySlot>[],
          growable: false,
        );
        final colHeights = List<double>.filled(columnCount, 0.0);

        for (final item in galleryItems) {
          var targetCol = 0;
          for (var c = 1; c < columnCount; c++) {
            if (colHeights[c] < colHeights[targetCol]) {
              targetCol = c;
            }
          }
          final topY = colHeights[targetCol];
          final estHeight = item.isSeries
              ? _estimateSeriesCardHeight(
                  item.series!,
                  columnWidth,
                  compact: isCompactCard,
                )
              : _estimateCardHeight(
                  item.entry!,
                  columnWidth,
                  compact: isCompactCard,
                );
          columns[targetCol].add(
            _MasonrySlot(
              item: item,
              topY: topY,
              bottomY: topY + estHeight,
            ),
          );
          colHeights[targetCol] = topY + estHeight + spacing;
        }

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;

        return SingleChildScrollView(
          controller: _gridScrollController,
          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20),
          child: ValueListenableBuilder<int>(
            valueListenable: _scrollBucket,
            builder: (context, bucket, _) {
              final approxOffset = bucket * 320.0;
              final visibleTop = approxOffset - 900.0;
              final visibleBottom = approxOffset + viewportH + 900.0;
              final renderTop = approxOffset - 1200.0;
              final renderBottom = approxOffset + viewportH + 1200.0;

              Widget buildSlotWidget(_MasonrySlot slot) {
                final loadImage =
                    slot.bottomY >= visibleTop && slot.topY <= visibleBottom;
                if (slot.item.isSeries) {
                  final group = slot.item.series!;
                  return RepaintBoundary(
                    key: ValueKey('series_${group.name}'),
                    child: PromptSeriesCard(
                      group: group,
                      compact: isCompactCard,
                      loadImage: loadImage,
                      onOpen: () => _openSeries(group.name),
                      onSendToAgent: () => _sendSeriesToAgent(group.name),
                      onManageMembers: () => _manageSeriesMembers(
                        initialSeriesName: group.name,
                      ),
                      onRename: () => _renameSeries(group.name),
                      onDissolve: () => _confirmDissolveSeries(group.name),
                    ),
                  );
                }
                final entry = slot.item.entry!;
                return RepaintBoundary(
                  key: ValueKey(entry.id),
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
                    onApply: (replace, asChar) => _applyCombo(
                      entry,
                      replace: replace,
                      asCharacter: asChar,
                    ),
                    onApplyStyle: entry.isStyle
                        ? (replace) =>
                              _applyStyleCombo(entry, replace: replace)
                        : null,
                    onSelectiveApply: entry.hasReferenceGuides
                        ? () => _handleSelectiveApply(entry)
                        : null,
                    onAddCharacterSelective:
                        entry.isCharacter && entry.hasReferenceGuides
                        ? () => _handleSelectiveApply(
                            entry,
                            initialAsCharacter: true,
                          )
                        : null,
                    onApplyPreciseRefsOnly: entry.hasPreciseReferences
                        ? () => _applyReferencesOnly(
                            entry,
                            precise: true,
                            vibe: false,
                          )
                        : null,
                    onApplyVibesOnly: entry.hasVibeReferences
                        ? () => _applyReferencesOnly(
                            entry,
                            precise: false,
                            vibe: true,
                          )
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
              }

              Widget buildColumn(List<_MasonrySlot> col) {
                if (col.isEmpty) return const SizedBox.shrink();
                if (!useVirtualization) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < col.length; i++) ...[
                        if (i > 0) SizedBox(height: spacing),
                        buildSlotWidget(col[i]),
                      ],
                    ],
                  );
                }
                final totalH = col.last.bottomY;
                var firstIdx = 0;
                while (firstIdx < col.length &&
                    col[firstIdx].bottomY < renderTop) {
                  firstIdx++;
                }
                var lastIdx = col.length - 1;
                while (lastIdx >= firstIdx &&
                    col[lastIdx].topY > renderBottom) {
                  lastIdx--;
                }
                if (firstIdx > lastIdx) {
                  return SizedBox(height: totalH);
                }
                final topSpacer = firstIdx > 0 ? col[firstIdx].topY : 0.0;
                final bottomSpacer = lastIdx < col.length - 1
                    ? (totalH - col[lastIdx].bottomY).clamp(
                        0.0,
                        double.infinity,
                      )
                    : 0.0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (topSpacer > 0) SizedBox(height: topSpacer),
                    for (var i = firstIdx; i <= lastIdx; i++) ...[
                      if (i > firstIdx) SizedBox(height: spacing),
                      buildSlotWidget(col[i]),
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
            },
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 600;
        final hPad = isNarrow ? 8.0 : 20.0;
        final spacing = isNarrow ? 8.0 : 14.0;
        final usableWidth = (constraints.maxWidth - hPad * 2).clamp(
          200.0,
          double.infinity,
        );
        final columnCount = _resolveColumnCount(usableWidth, isNarrow: isNarrow);
        final columnWidth =
            (usableWidth - (columnCount - 1) * spacing) / columnCount;
        final isCompactCard = isNarrow || columnWidth < 230.0;

        final columns = List.generate(
          columnCount,
          (_) => <_InboxMasonrySlot>[],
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
          final estHeight = _estimateInboxCardHeight(
            item,
            columnWidth,
            compact: isCompactCard,
          );
          columns[targetCol].add(
            _InboxMasonrySlot(
              item: item,
              topY: topY,
              bottomY: topY + estHeight,
            ),
          );
          colHeights[targetCol] = topY + estHeight + spacing;
        }

        final viewportH = constraints.maxHeight.isFinite
            ? constraints.maxHeight
            : 800.0;
        final useVirtualization = items.length > _kMasonryVirtualizeThreshold;

        return SingleChildScrollView(
          controller: _gridScrollController,
          padding: EdgeInsets.fromLTRB(hPad, 2, hPad, isNarrow ? 14 : 20),
          child: ValueListenableBuilder<int>(
            valueListenable: _scrollBucket,
            builder: (context, bucket, _) {
              final approxOffset = bucket * 320.0;
              final visibleTop = approxOffset - 900.0;
              final visibleBottom = approxOffset + viewportH + 900.0;
              final renderTop = approxOffset - 1200.0;
              final renderBottom = approxOffset + viewportH + 1200.0;

              Widget buildInboxSlot(_InboxMasonrySlot slot) {
                return RepaintBoundary(
                  key: ValueKey(slot.item.id),
                  child: PromptInboxCard(
                    item: slot.item,
                    compact: isCompactCard,
                    loadImage:
                        slot.bottomY >= visibleTop &&
                        slot.topY <= visibleBottom,
                    onInspect: () => _inspectInboxItem(slot.item),
                    onOrganizeWithAgent: () =>
                        _askAgentToOrganizeInbox(item: slot.item),
                    onManualConvert: () => _manualConvertInboxItem(slot.item),
                    onDelete: () => _deleteInboxItem(slot.item),
                  ),
                );
              }

              Widget buildInboxColumn(List<_InboxMasonrySlot> col) {
                if (col.isEmpty) return const SizedBox.shrink();
                if (!useVirtualization) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < col.length; i++) ...[
                        if (i > 0) SizedBox(height: spacing),
                        buildInboxSlot(col[i]),
                      ],
                    ],
                  );
                }
                final totalH = col.last.bottomY;
                var firstIdx = 0;
                while (firstIdx < col.length &&
                    col[firstIdx].bottomY < renderTop) {
                  firstIdx++;
                }
                var lastIdx = col.length - 1;
                while (lastIdx >= firstIdx &&
                    col[lastIdx].topY > renderBottom) {
                  lastIdx--;
                }
                if (firstIdx > lastIdx) {
                  return SizedBox(height: totalH);
                }
                final topSpacer = firstIdx > 0 ? col[firstIdx].topY : 0.0;
                final bottomSpacer = lastIdx < col.length - 1
                    ? (totalH - col[lastIdx].bottomY).clamp(
                        0.0,
                        double.infinity,
                      )
                    : 0.0;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (topSpacer > 0) SizedBox(height: topSpacer),
                    for (var i = firstIdx; i <= lastIdx; i++) ...[
                      if (i > firstIdx) SizedBox(height: spacing),
                      buildInboxSlot(col[i]),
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
                    Expanded(child: buildInboxColumn(columns[c])),
                  ],
                ],
              );
            },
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

class _MasonrySlot {
  final _GalleryCardItem item;
  final double topY;
  final double bottomY;

  const _MasonrySlot({
    required this.item,
    required this.topY,
    required this.bottomY,
  });
}

class _InboxMasonrySlot {
  final PromptInboxItem item;
  final double topY;
  final double bottomY;

  const _InboxMasonrySlot({
    required this.item,
    required this.topY,
    required this.bottomY,
  });
}
