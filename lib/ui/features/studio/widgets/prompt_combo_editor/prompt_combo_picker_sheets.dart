part of '../prompt_combo_edit_dialog.dart';

class _FieldLabel extends StatelessWidget {
  final String text;

  const _FieldLabel({required this.text});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w600,
        color: context.colors.textMuted,
      ),
    );
  }
}

/// 选择已有系列的锚定浮层（与模型选择器、词库选择器保持同一卡片与单行列表规范）
class _SeriesPickerPopoverSheet extends StatefulWidget {
  final List<PromptLibrarySeriesGroup> groups;
  final String currentSeries;

  const _SeriesPickerPopoverSheet({
    required this.groups,
    required this.currentSeries,
  });

  @override
  State<_SeriesPickerPopoverSheet> createState() =>
      _SeriesPickerPopoverSheetState();
}

class _SeriesPickerPopoverSheetState extends State<_SeriesPickerPopoverSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final currentLower = widget.currentSeries.trim().toLowerCase();
    final q = _query.trim().toLowerCase();
    final filtered = q.isEmpty
        ? widget.groups
        : widget.groups
              .where((g) => g.name.toLowerCase().contains(q))
              .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.smMd),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.groups.length >= 6) ...[
            AppSearchField(
              hintText: l10n.chatLibraryPickerSearchHint,
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Flexible(
            child: filtered.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xl,
                    ),
                    child: Center(
                      heightFactor: 1.0,
                      child: Icon(
                        Icons.search_off_rounded,
                        size: 20,
                        color: colors.textMuted,
                      ),
                    ),
                  )
                : AppPopoverListView(
                    padding: EdgeInsets.zero,
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final group = filtered[index];
                      final isSelected =
                          group.name.toLowerCase() == currentLower;
                      return AppTactileSurface(
                        tier: AppTactileTier.row,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        backgroundColor: isSelected ? colors.primaryTint : null,
                        hoverColor: isSelected
                            ? colors.primaryTint
                            : colors.mutedBackground.withValues(
                                alpha: AppOpacity.mutedHover,
                              ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.sm,
                        ),
                        semanticSelected: isSelected,
                        onTap: () =>
                            Navigator.of(context)
                                .pop(isSelected ? '' : group.name),
                        child: Row(
                          children: [
                            Icon(
                              Icons.layers_outlined,
                              size: 15,
                              color: isSelected
                                  ? colors.primary
                                  : colors.textMuted,
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                group.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: isSelected
                                      ? colors.primary
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              l10n.librarySeriesCountBadge(group.count),
                              style: TextStyle(
                                fontSize: 11,
                                color: colors.textMuted,
                              ),
                            ),
                            if (isSelected) ...[
                              const SizedBox(width: AppSpacing.sm),
                              Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: colors.primary,
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// 关联条目多选锚定浮层（支持搜索、分类快筛、一次勾选多条而不反复关闭）
class _LinkedEntriesMultiPickerSheet extends StatefulWidget {
  final List<PromptComboEntry> candidates;
  final List<String> selectedIds;
  final ValueChanged<String> onToggle;

  const _LinkedEntriesMultiPickerSheet({
    required this.candidates,
    required this.selectedIds,
    required this.onToggle,
  });

  @override
  State<_LinkedEntriesMultiPickerSheet> createState() =>
      _LinkedEntriesMultiPickerSheetState();
}

class _LinkedEntriesMultiPickerSheetState
    extends State<_LinkedEntriesMultiPickerSheet> {
  static const String _allKey = '__all__';
  String _query = '';
  String _category = _allKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final categories = <String>[];
    final seenCats = <String>{};
    for (final e in widget.candidates) {
      final cat = e.category.trim();
      if (cat.isNotEmpty && seenCats.add(cat)) categories.add(cat);
    }

    final q = _query.trim().toLowerCase();
    final filtered = widget.candidates
        .where((e) {
          if (_category != _allKey && e.category.trim() != _category) {
            return false;
          }
          if (q.isEmpty) return true;
          return e.title.toLowerCase().contains(q) ||
              e.series.toLowerCase().contains(q) ||
              e.tags.any((t) => t.toLowerCase().contains(q));
        })
        .toList(growable: false);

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
                  hintText: l10n.chatLibraryPickerSearchHint,
                  onChanged: (v) => setState(() => _query = v),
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
          if (categories.length > 1) ...[
            const SizedBox(height: AppSpacing.smMd),
            AppSegmentedPillBar<String>(
              scrollable: true,
              variant: AppPillVariant.soft,
              spacing: 4,
              itemPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.smMd,
                vertical: AppSpacing.xs,
              ),
              selectedValue: _category,
              onValueChanged: (v) => setState(() => _category = v),
              items: [
                AppSegmentedItem<String>(value: _allKey, label: l10n.commonAll),
                for (final cat in categories)
                  AppSegmentedItem<String>(
                    value: cat,
                    label: comboCategoryLabelOf(l10n, cat),
                    activeColor: PromptComboEntry.isCharacterCategory(cat)
                        ? colors.error
                        : null,
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.smMd),
          Flexible(
            child: filtered.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xxl,
                    ),
                    child: Center(
                      heightFactor: 1.0,
                      child: Icon(
                        Icons.search_off_rounded,
                        size: 22,
                        color: colors.textMuted,
                      ),
                    ),
                  )
                : AppPopoverListView(
                    padding: EdgeInsets.zero,
                    itemCount: filtered.length,
                    itemBuilder: (context, index) {
                      final entry = filtered[index];
                      final selected = widget.selectedIds.contains(entry.id);
                      final path = entry.previewImagePath?.trim();
                      final hasPreview =
                          path != null &&
                          path.isNotEmpty &&
                          !PromptImageProbe.isKnownMissing(path);
                      return AppTactileSurface(
                        tier: AppTactileTier.row,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        backgroundColor: selected ? colors.primaryTint : null,
                        hoverColor: selected
                            ? colors.primaryTint
                            : colors.mutedBackground.withValues(
                                alpha: AppOpacity.mutedHover,
                              ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.smMd,
                          vertical: AppSpacing.sm,
                        ),
                        semanticSelected: selected,
                        onTap: () {
                          widget.onToggle(entry.id);
                          setState(() {});
                        },
                        child: Row(
                          children: [
                            if (hasPreview)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.sm + 1,
                                ),
                                child: SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: Image(
                                    image: ResizeImage(
                                      localFileImageProvider(path),
                                      width: 64,
                                      height: 64,
                                      policy: ResizeImagePolicy.fit,
                                    ),
                                    fit: BoxFit.cover,
                                    alignment: Alignment.topCenter,
                                    gaplessPlayback: true,
                                  ),
                                ),
                              )
                            else
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: entry.isCharacter
                                      ? colors.errorSurface
                                      : colors.primaryTint,
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.sm + 1,
                                  ),
                                ),
                                child: Icon(
                                  libraryCategoryIcon(entry.category),
                                  size: 13.5,
                                  color: entry.isCharacter
                                      ? colors.error
                                      : colors.primary,
                                ),
                              ),
                            const SizedBox(width: AppSpacing.sm),
                            Expanded(
                              child: Text(
                                entry.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                  color: selected
                                      ? colors.primary
                                      : colors.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.sm),
                            Text(
                              comboCategoryLabelOf(l10n, entry.category),
                              style: TextStyle(
                                fontSize: 11,
                                color: entry.isCharacter
                                    ? colors.error
                                    : colors.textMuted,
                              ),
                            ),
                            if (selected) ...[
                              const SizedBox(width: AppSpacing.sm),
                              Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: colors.primary,
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
