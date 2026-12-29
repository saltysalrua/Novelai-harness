import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/prompt_image_probe.dart';
import 'package:novelai_harness/data/models/prompt_library_mention.dart';
import 'package:novelai_harness/data/models/prompt_library_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/l10n/model_label_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_action_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_empty_state.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_popover_list_view.dart';
import 'package:novelai_harness/ui/core/widgets/app_search_field.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/local_file_image.dart';
import 'package:novelai_harness/ui/features/studio/widgets/chat_mention_text_controller.dart';

const String _kAllFilterSentinel = '__all__';

/// 悬浮在 Agent 输入框上方的词库 `@` 补全面板：
/// 与模型/思考选择器 (`_ModelThinkingPickerSheet`) 及底部词库按钮浮层保持完全一致的
/// Notion 极简卡片语言（单行 40px 轻盈行高、柔和滑动胶囊筛条、零内嵌 Tooltip）。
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

  /// 当用户钻入某个系列查看其形态时非空
  final PromptLibrarySeriesGroup? expandedSeries;
  final ValueChanged<PromptLibrarySeriesGroup?>? onExpandSeries;

  /// 当前输入框已引用的归一化令牌集合（用于统一显示右侧勾选态）
  final Set<String> referencedTokens;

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
    this.referencedTokens = const {},
  });

  static const double rowHeight = 40.0;
  static const int maxVisibleRows = 7;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Material(
      color: Colors.transparent,
      child: Container(
        decoration: BoxDecoration(
          color: colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderDefault),
          boxShadow: context.shadowElevated,
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: _LibraryMentionListBody(
            items: items,
            selectedIndex: selectedIndex,
            maxListHeight: rowHeight * maxVisibleRows,
            activeFilter: activeFilter,
            availableCategories: availableCategories,
            hasSeries: hasSeries,
            expandedSeries: expandedSeries,
            referencedTokens: referencedTokens,
            onFilterChanged: onFilterChanged,
            onExpandSeries: onExpandSeries,
            onSelected: onSelected,
            onHovered: onHovered,
          ),
        ),
      ),
    );
  }
}

/// 输入栏底部词库按钮弹出的可视化关联选择器浮层：
/// 与 `_ModelThinkingPickerSheet` 采用完全相同的顶部搜索+关闭栏与列表行规范，
/// 主体与 `@` 补全面板 100% 复用同一个 `_LibraryMentionListBody`。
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
  PromptLibrarySeriesGroup? _expandedSeries;
  int _hoveredIndex = -1;

  List<MentionSuggestionItem> _resolveItems(List<PromptComboEntry> allEntries) {
    final expanded = _expandedSeries;
    if (expanded != null) {
      final members = resolveSeriesEntries(expanded.name, allEntries);
      if (members.isNotEmpty) {
        final freshGroup = PromptLibrarySeriesGroup(
          name: members.first.series.trim(),
          entries: members,
        );
        final q = _query.trim().toLowerCase();
        return [
          MentionSuggestionItem.series(freshGroup),
          for (final member in members)
            if (q.isEmpty ||
                member.title.toLowerCase().contains(q) ||
                member.tags.any((t) => t.toLowerCase().contains(q)) ||
                freshGroup.name.toLowerCase().contains(q))
              MentionSuggestionItem.entry(member),
        ];
      }
      _expandedSeries = null;
    }

    return matchMentionSuggestions(
      _query,
      allEntries,
      limit: 60,
      categoryFilter: _categoryFilter,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final allEntries = widget.entries;
    final referenced = widget.referencedTokensProvider();
    final categories = <String>[];
    final seenCats = <String>{};
    for (final e in allEntries) {
      final cat = e.category.trim();
      if (cat.isNotEmpty && seenCats.add(cat)) categories.add(cat);
    }
    final hasSeries = groupEntriesBySeries(allEntries).any((g) => g.count >= 2);
    final items = _resolveItems(allEntries);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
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
                  debounceDuration: const Duration(milliseconds: 150),
                  onChanged: (v) => setState(() {
                    _query = v;
                    _hoveredIndex = -1;
                  }),
                ),
              ),
              const SizedBox(width: AppSpacing.xsSm),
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
          const SizedBox(height: AppSpacing.smMd),
          Flexible(
            child: _LibraryMentionListBody(
              items: items,
              selectedIndex: _hoveredIndex,
              maxListHeight: 300,
              activeFilter: _categoryFilter,
              availableCategories: categories,
              hasSeries: hasSeries,
              expandedSeries: _expandedSeries,
              referencedTokens: referenced,
              onFilterChanged: (filter) => setState(() {
                _categoryFilter = filter;
                _expandedSeries = null;
                _hoveredIndex = -1;
              }),
              onExpandSeries: (series) => setState(() {
                _expandedSeries = series;
                _hoveredIndex = -1;
              }),
              onSelected: (index) {
                if (index < 0 || index >= items.length) return;
                final picked = items[index];
                // 未钻入系列时点击系列行直接进入该系列查看形态；进入后再点顶行引用整组或点具体形态
                if (picked.isSeries && _expandedSeries == null) {
                  setState(() {
                    _expandedSeries = picked.series;
                    _hoveredIndex = -1;
                  });
                  return;
                }
                widget.onToggleToken(picked.mentionToken);
                setState(() {});
              },
              onHovered: (index) {
                if (_hoveredIndex != index) {
                  setState(() => _hoveredIndex = index);
                }
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// `@` 浮层与底部词库按钮共用的统一列表主体（对齐 `_ModelThinkingPickerSheet` 与 `AppSegmentedPillBar`）：
/// - 顶部：平滑滑动 `AppSegmentedPillBar(AppPillVariant.soft)`，或在钻入系列时展示极简返回行
/// - 列表：单行 40px 轻盈列表项；系列行整行点击进入形态列表（右侧仅静默 `N 项 ›`），零冗余按钮与 Tooltip
class _LibraryMentionListBody extends StatefulWidget {
  final List<MentionSuggestionItem> items;
  final int selectedIndex;
  final double maxListHeight;
  final String? activeFilter;
  final List<String> availableCategories;
  final bool hasSeries;
  final PromptLibrarySeriesGroup? expandedSeries;
  final Set<String> referencedTokens;
  final ValueChanged<String?>? onFilterChanged;
  final ValueChanged<PromptLibrarySeriesGroup?>? onExpandSeries;
  final ValueChanged<int> onSelected;
  final ValueChanged<int>? onHovered;

  const _LibraryMentionListBody({
    required this.items,
    required this.selectedIndex,
    required this.maxListHeight,
    required this.activeFilter,
    required this.availableCategories,
    required this.hasSeries,
    required this.expandedSeries,
    required this.referencedTokens,
    required this.onFilterChanged,
    required this.onExpandSeries,
    required this.onSelected,
    required this.onHovered,
  });

  @override
  State<_LibraryMentionListBody> createState() =>
      _LibraryMentionListBodyState();
}

class _LibraryMentionListBodyState extends State<_LibraryMentionListBody> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant _LibraryMentionListBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.expandedSeries?.name != widget.expandedSeries?.name &&
        _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    } else if (oldWidget.selectedIndex != widget.selectedIndex &&
        widget.selectedIndex >= 0 &&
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
    final l10n = context.l10n;
    final showFilterRow =
        widget.expandedSeries != null ||
        (widget.onFilterChanged != null &&
            (widget.hasSeries || widget.availableCategories.length > 1));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showFilterRow) ...[
          if (widget.expandedSeries != null)
            _buildExpandedSeriesHeader(context, widget.expandedSeries!)
          else
            _buildFilterBar(context),
          const SizedBox(height: AppSpacing.smMd),
        ],
        Flexible(
          child: widget.items.isEmpty
              ? AppEmptyState(
                  isCompact: true,
                  icon: Icons.search_off_rounded,
                  title: l10n.chatLibraryPickerEmpty,
                )
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: widget.maxListHeight),
                  child: AppPopoverListView(
                    controller: _scrollController,
                    padding: EdgeInsets.zero,
                    itemExtent: CharacterMentionPanel.rowHeight,
                    itemCount: widget.items.length,
                    itemBuilder: (context, index) {
                      final item = widget.items[index];
                      final isHighlighted = index == widget.selectedIndex;
                      final isChecked = widget.referencedTokens.contains(
                        item.mentionToken.trim().toLowerCase(),
                      );
                      return _LibraryMentionRow(
                        item: item,
                        isHighlighted: isHighlighted,
                        isChecked: isChecked,
                        insideSeriesView: widget.expandedSeries != null,
                        onHover: () => widget.onHovered?.call(index),
                        onTap: () => widget.onSelected(index),
                      );
                    },
                  ),
                ),
        ),
      ],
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
        AppTactileSurface(
          tier: AppTactileTier.micro,
          onTap: () => widget.onExpandSeries?.call(null),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          hoverColor: colors.mutedBackground.withValues(
            alpha: AppOpacity.mutedHover,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.xs,
          ),
          semanticLabel: l10n.commonBack,
          semanticButton: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.arrow_back_rounded,
                size: 15,
                color: colors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                l10n.commonBack,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(
            series.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
        ),
        Text(
          l10n.librarySeriesCountBadge(series.count),
          style: TextStyle(fontSize: 11.5, color: colors.textMuted),
        ),
      ],
    );
  }

  Widget _buildFilterBar(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final selected = widget.activeFilter ?? _kAllFilterSentinel;
    return AppSegmentedPillBar<String>(
      scrollable: true,
      variant: AppPillVariant.soft,
      spacing: 4,
      itemPadding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: AppSpacing.xs,
      ),
      selectedValue: selected,
      onValueChanged: (val) =>
          widget.onFilterChanged?.call(val == _kAllFilterSentinel ? null : val),
      items: [
        AppSegmentedItem<String>(
          value: _kAllFilterSentinel,
          label: l10n.commonAll,
        ),
        if (widget.hasSeries)
          AppSegmentedItem<String>(
            value: kMentionFilterSeries,
            label: l10n.librarySeriesLabel,
            icon: Icons.layers_outlined,
          ),
        for (final cat in widget.availableCategories)
          AppSegmentedItem<String>(
            value: cat,
            label: comboCategoryLabelOf(l10n, cat),
            activeColor: PromptComboEntry.isCharacterCategory(cat)
                ? colors.error
                : null,
          ),
      ],
    );
  }
}

/// 统一的极简单行列表项（对齐 `_ModelThinkingPickerSheet` 与 `_AppDropdownPopoverSheet`）
class _LibraryMentionRow extends StatelessWidget {
  final MentionSuggestionItem item;
  final bool isHighlighted;
  final bool isChecked;
  final bool insideSeriesView;
  final VoidCallback onHover;
  final VoidCallback onTap;

  const _LibraryMentionRow({
    required this.item,
    required this.isHighlighted,
    required this.isChecked,
    required this.insideSeriesView,
    required this.onHover,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final active = isHighlighted || isChecked;
    final isSeriesFolder = item.isSeries && !insideSeriesView;

    final String title;
    final String trailingMeta;
    final Color metaColor;
    final String? previewPath;
    final String? category;

    if (item.isSeries) {
      final group = item.series!;
      title = insideSeriesView
          ? l10n.chatLibraryMentionWholeSeries(group.count)
          : group.name;
      trailingMeta = insideSeriesView
          ? ''
          : l10n.librarySeriesCountBadge(group.count);
      metaColor = colors.textMuted;
      previewPath = group.coverImagePath;
      category = null;
    } else {
      final entry = item.entry!;
      title = entry.title;
      trailingMeta = comboCategoryLabelOf(l10n, entry.category);
      metaColor = entry.isCharacter ? colors.error : colors.textMuted;
      previewPath = entry.previewImagePath?.trim();
      category = entry.category;
    }

    final hasValidPreview =
        previewPath != null &&
        previewPath.isNotEmpty &&
        !PromptImageProbe.isKnownMissing(previewPath);

    return MouseRegion(
      onEnter: (_) => onHover(),
      child: AppTactileSurface(
        tier: AppTactileTier.row,
        onTap: onTap,
        height: CharacterMentionPanel.rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
        borderRadius: BorderRadius.circular(AppRadius.md),
        backgroundColor: isHighlighted
            ? colors.primaryTint
            : (isChecked
                  ? colors.primaryTint.withValues(alpha: AppOpacity.mutedSoft)
                  : null),
        hoverColor: isHighlighted
            ? colors.primaryTint
            : colors.mutedBackground.withValues(alpha: AppOpacity.mutedHover),
        semanticLabel: title,
        semanticSelected: isChecked,
        child: Row(
          children: [
            _MentionAvatar(
              previewPath: hasValidPreview ? previewPath : null,
              category: category,
              isSeries: item.isSeries,
              size: 24,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: active ? colors.primary : colors.textPrimary,
                ),
              ),
            ),
            if (trailingMeta.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.sm),
              Text(
                trailingMeta,
                style: TextStyle(fontSize: 11, color: metaColor),
              ),
            ],
            if (isSeriesFolder) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: active ? colors.primary : colors.textMuted,
              ),
            ] else if (isChecked) ...[
              const SizedBox(width: AppSpacing.sm),
              Icon(Icons.check_rounded, size: 16, color: colors.primary),
            ],
          ],
        ),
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
    this.size = 24,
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
            image: localFileImageProvider(
              path,
              cacheWidth: 64,
              cacheHeight: 64,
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
        size: size * 0.55,
        color: isChar ? colors.error : colors.primary,
      ),
    );
  }
}

/// 点击输入框中行内 `@` 关联胶囊后弹出的快捷浮层（与模型选择器、词库选择器完全同源）：
/// - 若属于系列：支持一键原地切换同系列形态或切换为整个系列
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
      padding: const EdgeInsets.all(AppSpacing.md),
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
                size: 28,
              ),
              const SizedBox(width: AppSpacing.sm),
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
                        fontWeight: FontWeight.w600,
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
            const SizedBox(height: AppSpacing.sm),
            Text(
              summary,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                height: 1.4,
                color: colors.textMuted,
              ),
            ),
          ],
          if (parentSeries case final series?) ...[
            const SizedBox(height: AppSpacing.smMd),
            Text(
              l10n.chatLibraryMentionSwitchForm,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.xsSm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: AppPopoverListView(
                padding: EdgeInsets.zero,
                itemExtent: CharacterMentionPanel.rowHeight,
                itemCount: series.entries.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return _LibraryMentionRow(
                      item: MentionSuggestionItem.series(series),
                      isHighlighted: false,
                      isChecked: seriesGroup != null,
                      insideSeriesView: true,
                      onHover: () {},
                      onTap: () {
                        Navigator.of(context).pop();
                        if (seriesGroup == null) {
                          onSwapToken(formatSeriesMentionToken(series.name));
                        }
                      },
                    );
                  }
                  final form = series.entries[index - 1];
                  return _LibraryMentionRow(
                    item: MentionSuggestionItem.entry(form),
                    isHighlighted: false,
                    isChecked: entry?.id == form.id,
                    insideSeriesView: true,
                    onHover: () {},
                    onTap: () {
                      Navigator.of(context).pop();
                      if (entry?.id != form.id) {
                        onSwapToken(form.title);
                      }
                    },
                  );
                },
              ),
            ),
          ],
          if (linked.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.smMd),
            Text(
              l10n.chatLibraryMentionLinkedEntries,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.textMuted,
              ),
            ),
            const SizedBox(height: AppSpacing.xsSm),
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
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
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
}
