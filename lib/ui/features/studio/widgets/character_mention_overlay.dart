import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../data/models/prompt_library_models.dart';
import '../../../../data/services/prompt_image_probe.dart';
import '../../../../data/services/prompt_library_mention.dart';
import '../../../core/context_l10n.dart';
import '../../../core/l10n/model_label_l10n.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/theme/theme_context_extensions.dart';
import '../../../core/widgets/app_action_button.dart';
import '../../../core/widgets/app_autocomplete_panel.dart';
import '../../../core/widgets/app_badge.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_search_field.dart';
import '../../../core/widgets/app_tool_chip.dart';
import 'chat_mention_text_controller.dart';

/// 悬浮在 Agent 输入框上方的词库 `@` 补全面板（支持系列与全部分类条目、分类快筛与系列形态展开）
class CharacterMentionPanel extends StatelessWidget {
  final List<MentionSuggestionItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onHovered;

  /// 当前分类/系列快筛（null 表示全部，[kMentionFilterSeries] 表示仅系列）
  final String? activeFilter;
  final List<String> availableCategories;
  final bool hasSeries;
  final ValueChanged<String?>? onFilterChanged;

  /// 当用户在 `@` 浮层中展开某个系列查看其具体形态时非空
  final PromptLibrarySeriesGroup? expandedSeries;
  final ValueChanged<PromptLibrarySeriesGroup?>? onExpandSeries;

  const CharacterMentionPanel({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    this.onHovered,
    this.activeFilter,
    this.availableCategories = const [],
    this.hasSeries = false,
    this.onFilterChanged,
    this.expandedSeries,
    this.onExpandSeries,
  });

  static const double rowHeight = 46.0;
  static const int maxVisibleRows = 6;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showFilterBar =
        expandedSeries != null ||
        (onFilterChanged != null &&
            (hasSeries || availableCategories.length > 1));

    final listPanel = AppAutocompletePanel<MentionSuggestionItem>(
      items: items,
      selectedIndex: selectedIndex,
      maxHeight: rowHeight * maxVisibleRows + 8,
      padding: const EdgeInsets.all(4),
      onSelect: (item) {
        final idx = items.indexOf(item);
        if (idx >= 0) onSelected(idx);
      },
      onHover: onHovered,
      itemBuilder: (context, item, index, isSelected) {
        if (item.isSeries) {
          return _buildSeriesRow(
            context,
            item.series!,
            isSelected: isSelected,
          );
        }
        return _buildEntryRow(context, item.entry!, isSelected: isSelected);
      },
    );

    if (!showFilterBar) return listPanel;

    return Container(
      decoration: BoxDecoration(
        color: colors.cardBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: colors.borderDefault),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 5),
            decoration: BoxDecoration(
              color: colors.elevatedBackground,
              border: Border(bottom: BorderSide(color: colors.borderSubtle)),
            ),
            child: expandedSeries != null
                ? _buildExpandedSeriesHeader(context, expandedSeries!)
                : _buildFilterPills(context, l10n),
          ),
          _EmbeddedAutocompleteList(
            items: items,
            selectedIndex: selectedIndex,
            maxHeight: rowHeight * maxVisibleRows + 6,
            onSelected: onSelected,
            onHovered: onHovered,
            itemBuilder: (context, item, index, isSelected) {
              if (item.isSeries) {
                return _buildSeriesRow(
                  context,
                  item.series!,
                  isSelected: isSelected,
                );
              }
              return _buildEntryRow(
                context,
                item.entry!,
                isSelected: isSelected,
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedSeriesHeader(
    BuildContext context,
    PromptLibrarySeriesGroup series,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Row(
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => onExpandSeries?.call(null),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              decoration: BoxDecoration(
                color: colors.cardBackground,
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.arrow_back_rounded,
                    size: 13,
                    color: colors.textSecondary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    l10n.chatLibraryMentionBackToAll,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Icon(Icons.layers_outlined, size: 13.5, color: colors.primary),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            '${series.name} (${series.count})',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterPills(BuildContext context, dynamic l10n) {
    final colors = context.colors;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _OverlayFilterPill(
            label: context.l10n.chatLibraryPickerAll,
            selected: activeFilter == null,
            onTap: () => onFilterChanged?.call(null),
          ),
          if (hasSeries) ...[
            const SizedBox(width: 4),
            _OverlayFilterPill(
              icon: Icons.layers_outlined,
              label: context.l10n.chatLibraryPickerSeriesTab,
              selected: activeFilter == kMentionFilterSeries,
              onTap: () => onFilterChanged?.call(kMentionFilterSeries),
            ),
          ],
          for (final cat in availableCategories) ...[
            const SizedBox(width: 4),
            _OverlayFilterPill(
              label: comboCategoryLabelOf(context.l10n, cat),
              selected: activeFilter == cat,
              activeColor: PromptComboEntry.isCharacterCategory(cat)
                  ? colors.error
                  : null,
              onTap: () => onFilterChanged?.call(cat),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSeriesRow(
    BuildContext context,
    PromptLibrarySeriesGroup group, {
    required bool isSelected,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final previewPath = group.coverImagePath;
    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);
    final memberPreview = group.entries
        .take(4)
        .map((e) => e.title)
        .join(' · ');

    return Container(
      height: rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isSelected ? colors.primaryTint : null,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          _MentionAvatar(
            previewPath: hasValidPreview ? previewPath : null,
            isSeries: true,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        group.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryTint,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        '${l10n.librarySeriesLabel} · ${group.count}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: colors.primary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (memberPreview.isNotEmpty)
                  Text(
                    memberPreview,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                  ),
              ],
            ),
          ),
          if (onExpandSeries != null) ...[
            const SizedBox(width: 4),
            Tooltip(
              message: l10n.chatLibraryMentionExpandSeries,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onExpandSeries!(group),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: colors.elevatedBackground,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEntryRow(
    BuildContext context,
    PromptComboEntry entry, {
    required bool isSelected,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final previewPath = entry.previewImagePath?.trim();
    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);
    final snippet = entry.tags.isNotEmpty
        ? entry.tags.join(', ')
        : entry.displayPromptSummary.replaceAll('\n', ' ');
    final catLabel = comboCategoryLabelOf(l10n, entry.category);

    return Container(
      height: rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isSelected ? colors.primaryTint : null,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          _MentionAvatar(
            previewPath: hasValidPreview ? previewPath : null,
            category: entry.category,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        entry.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: entry.isCharacter
                            ? colors.errorSurface
                            : colors.mutedBackground,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        catLabel,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w500,
                          color: entry.isCharacter
                              ? colors.error
                              : colors.textMuted,
                        ),
                      ),
                    ),
                    if (entry.hasSeries && expandedSeries == null) ...[
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4.5,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primaryTint.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          entry.series.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w500,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (snippet.isNotEmpty)
                  Text(
                    snippet,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                  ),
              ],
            ),
          ),
          if (entry.hasReferenceGuides) ...[
            const SizedBox(width: 6),
            Icon(
              Icons.style_outlined,
              size: 13,
              color: colors.primary.withValues(alpha: 0.8),
            ),
          ],
        ],
      ),
    );
  }
}

class _OverlayFilterPill extends StatelessWidget {
  final IconData? icon;
  final String label;
  final bool selected;
  final Color? activeColor;
  final VoidCallback onTap;

  const _OverlayFilterPill({
    this.icon,
    required this.label,
    required this.selected,
    this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = activeColor ?? colors.primary;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
          decoration: BoxDecoration(
            color: selected
                ? accent.withValues(alpha: 0.14)
                : colors.cardBackground,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 11.5,
                  color: selected ? accent : colors.textMuted,
                ),
                const SizedBox(width: 3),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? accent : colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmbeddedAutocompleteList extends StatefulWidget {
  final List<MentionSuggestionItem> items;
  final int selectedIndex;
  final double maxHeight;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onHovered;
  final Widget Function(
    BuildContext context,
    MentionSuggestionItem item,
    int index,
    bool isSelected,
  )
  itemBuilder;

  const _EmbeddedAutocompleteList({
    required this.items,
    required this.selectedIndex,
    required this.maxHeight,
    required this.onSelected,
    this.onHovered,
    required this.itemBuilder,
  });

  @override
  State<_EmbeddedAutocompleteList> createState() =>
      _EmbeddedAutocompleteListState();
}

class _EmbeddedAutocompleteListState extends State<_EmbeddedAutocompleteList> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _EmbeddedAutocompleteList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _scrollController.hasClients) {
      final targetY = widget.selectedIndex * CharacterMentionPanel.rowHeight;
      final viewport = _scrollController.position.viewportDimension;
      final offset = _scrollController.offset;
      if (targetY < offset) {
        _scrollController.jumpTo(targetY);
      } else if (targetY + CharacterMentionPanel.rowHeight >
          offset + viewport) {
        _scrollController.jumpTo(
          (targetY + CharacterMentionPanel.rowHeight - viewport).clamp(
            0.0,
            _scrollController.position.maxScrollExtent,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (widget.items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 18),
        child: Center(
          child: Text(
            context.l10n.chatLibraryPickerEmpty,
            style: TextStyle(fontSize: 12, color: colors.textMuted),
          ),
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: widget.maxHeight),
      child: ListView.builder(
        controller: _scrollController,
        shrinkWrap: true,
        padding: const EdgeInsets.all(4),
        itemCount: widget.items.length,
        itemBuilder: (context, index) {
          final item = widget.items[index];
          final isSelected = index == widget.selectedIndex;
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => widget.onHovered?.call(index),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onSelected(index),
              child: widget.itemBuilder(context, item, index, isSelected),
            ),
          );
        },
      ),
    );
  }
}

class _MentionAvatar extends StatelessWidget {
  final String? previewPath;
  final String? category;
  final bool isSeries;
  final double size;

  const _MentionAvatar({
    required this.previewPath,
    this.category,
    this.isSeries = false,
    this.size = 30,
  });

  @override
  Widget build(BuildContext context) {
    final path = previewPath;
    if (path != null) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.sm + 1),
        child: SizedBox(
          width: size,
          height: size,
          child: Image(
            image: ResizeImage(
              FileImage(File(path)),
              width: 72,
              height: 72,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => _fallbackIcon(context),
          ),
        ),
      );
    }
    return _fallbackIcon(context);
  }

  Widget _fallbackIcon(BuildContext context) {
    final colors = context.colors;
    final isChar =
        !isSeries &&
        category != null &&
        PromptComboEntry.isCharacterCategory(category!);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isChar ? colors.errorSurface : colors.primaryTint,
        borderRadius: BorderRadius.circular(AppRadius.sm + 1),
      ),
      child: Icon(
        libraryCategoryIcon(category, isSeries: isSeries),
        size: size * 0.5,
        color: isChar ? colors.error : colors.primary,
      ),
    );
  }
}

/// 输入栏底部 `@` / 词库按钮弹出的可视化词库关联选择器浮层：
/// - 支持搜索、分类/系列筛选、系列折叠展开、整组引用与多选勾选插入/移除
class LibraryMentionPickerSheet extends StatefulWidget {
  final List<PromptComboEntry> entries;
  final Set<String> Function() referencedTokensProvider;
  final ValueChanged<String> onToggleToken;

  const LibraryMentionPickerSheet({
    super.key,
    required this.entries,
    required this.referencedTokensProvider,
    required this.onToggleToken,
  });

  @override
  State<LibraryMentionPickerSheet> createState() =>
      _LibraryMentionPickerSheetState();
}

class _LibraryMentionPickerSheetState extends State<LibraryMentionPickerSheet> {
  String _query = '';
  String? _categoryFilter;
  final Set<String> _expandedSeriesKeys = {};

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final referenced = widget.referencedTokensProvider();
    final allSeries = groupEntriesBySeries(widget.entries);
    final categories = <String>[];
    final seenCats = <String>{};
    for (final e in widget.entries) {
      final cat = e.category.trim();
      if (cat.isNotEmpty && seenCats.add(cat)) categories.add(cat);
    }

    final q = _query.trim().toLowerCase();
    final filteredSeries = allSeries
        .where((g) {
          if (_categoryFilter != null &&
              _categoryFilter != kMentionFilterSeries) {
            return false;
          }
          if (q.isEmpty) return true;
          return g.name.toLowerCase().contains(q) ||
              g.entries.any(
                (e) =>
                    e.title.toLowerCase().contains(q) ||
                    e.tags.any((t) => t.toLowerCase().contains(q)),
              );
        })
        .toList(growable: false);

    final seriesMemberIds = <String>{
      if (_categoryFilter == null && q.isEmpty)
        for (final g in filteredSeries)
          if (g.count >= 2)
            for (final e in g.entries) e.id,
    };

    final filteredEntries = _categoryFilter == kMentionFilterSeries
        ? const <PromptComboEntry>[]
        : widget.entries
              .where((e) {
                if (seriesMemberIds.contains(e.id)) return false;
                if (_categoryFilter != null &&
                    e.category.trim() != _categoryFilter) {
                  return false;
                }
                if (q.isEmpty) return true;
                return e.title.toLowerCase().contains(q) ||
                    e.series.toLowerCase().contains(q) ||
                    e.tags.any((t) => t.toLowerCase().contains(q)) ||
                    e.prompt.toLowerCase().contains(q);
              })
              .toList(growable: false);

    final visibleSeries = _categoryFilter == kMentionFilterSeries
        ? filteredSeries
        : filteredSeries
              .where((g) => g.count >= 2 || q.isNotEmpty)
              .toList(growable: false);

    final isEmpty = visibleSeries.isEmpty && filteredEntries.isEmpty;

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: AppSearchField(
                  key: const ValueKey('chat_library_picker_search'),
                  hintText: l10n.chatLibraryPickerSearchHint,
                  debounceDuration: Duration.zero,
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              const SizedBox(width: 6),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 32,
                iconSize: 16,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.close,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          if (allSeries.isNotEmpty || categories.length > 1) ...[
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  AppToolChip(
                    label: l10n.chatLibraryPickerAll,
                    isSelected: _categoryFilter == null,
                    variant: AppToolChipVariant.tinted,
                    unselectedBackgroundColor: colors.elevatedBackground,
                    fontSize: 11,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onTap: () => setState(() => _categoryFilter = null),
                  ),
                  if (allSeries.isNotEmpty) ...[
                    const SizedBox(width: 5),
                    AppToolChip(
                      icon: Icons.layers_outlined,
                      label: l10n.chatLibraryPickerSeriesTab,
                      isSelected: _categoryFilter == kMentionFilterSeries,
                      variant: AppToolChipVariant.tinted,
                      unselectedBackgroundColor: colors.elevatedBackground,
                      fontSize: 11,
                      iconSize: 12.5,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      onTap: () => setState(
                        () => _categoryFilter = kMentionFilterSeries,
                      ),
                    ),
                  ],
                  for (final cat in categories) ...[
                    const SizedBox(width: 5),
                    AppToolChip(
                      label: comboCategoryLabelOf(l10n, cat),
                      isSelected: _categoryFilter == cat,
                      variant: AppToolChipVariant.tinted,
                      unselectedBackgroundColor: colors.elevatedBackground,
                      fontSize: 11,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      onTap: () => setState(() => _categoryFilter = cat),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 8),
          Flexible(
            child: isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        l10n.chatLibraryPickerEmpty,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.zero,
                    shrinkWrap: true,
                    children: [
                      for (final group in visibleSeries)
                        _buildSeriesGroupBlock(
                          context,
                          group,
                          referenced: referenced,
                          forceExpanded: q.isNotEmpty,
                        ),
                      for (final entry in filteredEntries)
                        _buildPickerEntryTile(
                          context,
                          entry,
                          referenced: referenced,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildSeriesGroupBlock(
    BuildContext context,
    PromptLibrarySeriesGroup group, {
    required Set<String> referenced,
    required bool forceExpanded,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final key = group.name.toLowerCase();
    final expanded = forceExpanded || _expandedSeriesKeys.contains(key);
    final seriesToken = formatSeriesMentionToken(group.name);
    final seriesSelected = referenced.contains(seriesToken.toLowerCase());
    final previewPath = group.coverImagePath;
    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: seriesSelected
              ? colors.primary.withValues(alpha: 0.45)
              : colors.borderSubtle,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: () {
              setState(() {
                if (_expandedSeriesKeys.contains(key)) {
                  _expandedSeriesKeys.remove(key);
                } else {
                  _expandedSeriesKeys.add(key);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.keyboard_arrow_right_rounded,
                    size: 16,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: 4),
                  _MentionAvatar(
                    previewPath: hasValidPreview ? previewPath : null,
                    isSeries: true,
                    size: 28,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                group.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            AppBadge.pill(
                              label: '${group.count}',
                              variant: AppBadgeVariant.primary,
                              fontSize: 9.5,
                            ),
                          ],
                        ),
                        Text(
                          group.entries.take(3).map((e) => e.title).join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  AppToolChip(
                    icon: seriesSelected
                        ? Icons.check_rounded
                        : Icons.layers_outlined,
                    label: l10n.chatLibraryPickerInsertSeries,
                    isSelected: seriesSelected,
                    variant: AppToolChipVariant.tinted,
                    unselectedBackgroundColor: colors.cardBackground,
                    fontSize: 10.5,
                    iconSize: 12,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    onTap: () {
                      widget.onToggleToken(seriesToken);
                      setState(() {});
                    },
                  ),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            Divider(height: 1, thickness: 1, color: colors.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
              child: Column(
                children: [
                  for (final member in group.entries)
                    _buildPickerEntryTile(
                      context,
                      member,
                      referenced: referenced,
                      indented: true,
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPickerEntryTile(
    BuildContext context,
    PromptComboEntry entry, {
    required Set<String> referenced,
    bool indented = false,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;
    final selected = referenced.contains(entry.title.trim().toLowerCase());
    final previewPath = entry.previewImagePath?.trim();
    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);
    final snippet = entry.displayPromptSummary.replaceAll('\n', ' ');

    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () {
        widget.onToggleToken(entry.title);
        setState(() {});
      },
      child: AnimatedContainer(
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        padding: EdgeInsets.symmetric(
          horizontal: indented ? 6 : 8,
          vertical: 6,
        ),
        decoration: BoxDecoration(
          color: selected ? colors.primaryTint : null,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: [
            _MentionAvatar(
              previewPath: hasValidPreview ? previewPath : null,
              category: entry.category,
              size: indented ? 24 : 28,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: selected
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: selected
                                ? colors.primary
                                : colors.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        comboCategoryLabelOf(l10n, entry.category),
                        style: TextStyle(
                          fontSize: 10,
                          color: entry.isCharacter
                              ? colors.error
                              : colors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  if (snippet.isNotEmpty)
                    Text(
                      snippet,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 10.5, color: colors.textMuted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              selected ? Icons.check_circle_rounded : Icons.add_circle_outline,
              size: 16,
              color: selected ? colors.primary : colors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// 点击输入框中行内 `@` 关联胶囊后弹出的快捷浮层：
/// - 若属于系列：支持一键原地切换为同系列其他形态（如不同发型/服装）或切换为整个系列
/// - 若有显式关联条目：支持一键附加关联词条
/// - 支持快速移除当前关联胶囊
class MentionChipPopoverSheet extends StatelessWidget {
  final String rawToken;
  final List<PromptComboEntry> allEntries;
  final ValueChanged<String> onSwapToken;
  final ValueChanged<String> onAppendToken;
  final VoidCallback onRemove;

  const MentionChipPopoverSheet({
    super.key,
    required this.rawToken,
    required this.allEntries,
    required this.onSwapToken,
    required this.onAppendToken,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final seriesGroup = findSeriesGroupByMentionToken(rawToken, allEntries);
    final entry = seriesGroup == null
        ? findCharacterByMentionToken(rawToken, allEntries)
        : null;

    final PromptLibrarySeriesGroup? parentSeries;
    if (seriesGroup != null) {
      parentSeries = seriesGroup;
    } else if (entry != null && entry.hasSeries) {
      final members = resolveSeriesEntries(entry.series, allEntries);
      parentSeries = members.length >= 2
          ? PromptLibrarySeriesGroup(
              name: entry.series.trim(),
              entries: members,
            )
          : null;
    } else {
      parentSeries = null;
    }

    final linked = entry != null
        ? resolveLinkedLibraryEntries(entry, allEntries)
        : const <PromptComboEntry>[];

    final previewPath =
        seriesGroup?.coverImagePath ?? entry?.previewImagePath?.trim();
    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);
    final summary = entry?.displayPromptSummary.replaceAll('\n', ' ') ?? '';

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _MentionAvatar(
                previewPath: hasValidPreview ? previewPath : null,
                category: entry?.category,
                isSeries: seriesGroup != null,
                size: 32,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      seriesGroup?.name ?? entry?.title ?? rawToken,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      seriesGroup != null
                          ? '${l10n.librarySeriesLabel} · ${l10n.librarySeriesCountBadge(seriesGroup.count)}'
                          : (entry != null
                                ? comboCategoryLabelOf(l10n, entry.category)
                                : ''),
                      style: TextStyle(fontSize: 11, color: colors.textMuted),
                    ),
                  ],
                ),
              ),
              AppIconButton(
                icon: Icons.delete_outline_rounded,
                size: 28,
                iconSize: 15,
                iconColor: colors.error,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.chatLibraryMentionRemoveTooltip,
                onPressed: () {
                  Navigator.of(context).pop();
                  onRemove();
                },
              ),
            ],
          ),
          if (summary.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                height: 1.4,
                color: colors.textSecondary,
              ),
            ),
          ],
          if (parentSeries != null) ...[
            const SizedBox(height: 10),
            Text(
              l10n.chatLibraryMentionSwitchForm,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  _buildSwitchRow(
                    context,
                    title: l10n.chatLibraryMentionWholeSeries(
                      parentSeries.count,
                    ),
                    previewPath: parentSeries.coverImagePath,
                    isSeries: true,
                    isCurrent: seriesGroup != null,
                    onTap: () {
                      Navigator.of(context).pop();
                      onSwapToken(formatSeriesMentionToken(parentSeries!.name));
                    },
                  ),
                  for (final form in parentSeries.entries)
                    _buildSwitchRow(
                      context,
                      title: form.title,
                      subtitle: comboCategoryLabelOf(l10n, form.category),
                      category: form.category,
                      previewPath: form.previewImagePath,
                      isCurrent: entry?.id == form.id,
                      onTap: () {
                        Navigator.of(context).pop();
                        onSwapToken(form.title);
                      },
                    ),
                ],
              ),
            ),
          ],
          if (linked.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              l10n.chatLibraryMentionLinkedEntries,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final le in linked)
                  AppActionButton(
                    icon: Icons.add_rounded,
                    iconSize: 13,
                    label: le.title,
                    variant: AppActionButtonVariant.outlined,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onPressed: () {
                      Navigator.of(context).pop();
                      onAppendToken(le.title);
                    },
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSwitchRow(
    BuildContext context, {
    required String title,
    String? subtitle,
    String? category,
    String? previewPath,
    bool isSeries = false,
    required bool isCurrent,
    required VoidCallback onTap,
  }) {
    final colors = context.colors;
    final cleanPath = previewPath?.trim();
    final hasValid =
        cleanPath != null &&
        cleanPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(cleanPath);
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: isCurrent ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        decoration: BoxDecoration(
          color: isCurrent ? colors.primaryTint : null,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          children: [
            _MentionAvatar(
              previewPath: hasValid ? cleanPath : null,
              category: category,
              isSeries: isSeries,
              size: 22,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isCurrent ? FontWeight.w600 : FontWeight.w500,
                  color: isCurrent ? colors.primary : colors.textPrimary,
                ),
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(width: 6),
              Text(
                subtitle,
                style: TextStyle(fontSize: 10, color: colors.textMuted),
              ),
            ],
            if (isCurrent) ...[
              const SizedBox(width: 6),
              Icon(Icons.check_rounded, size: 14, color: colors.primary),
            ],
          ],
        ),
      ),
    );
  }
}
