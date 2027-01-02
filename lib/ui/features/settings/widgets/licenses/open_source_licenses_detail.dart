part of '../open_source_licenses_page.dart';

class _PackageLicenseGroup {
  final String packageName;
  final List<LicenseEntry> rawEntries;

  const _PackageLicenseGroup({
    required this.packageName,
    required this.rawEntries,
  });

  int get entryCount => rawEntries.length;
}

class _LicenseDocumentCache {
  final Map<String, List<List<LicenseParagraph>>> _materialized = {};
  final Map<String, List<_LicenseDetailRow>> _flattenedRows = {};

  void clear() {
    _materialized.clear();
    _flattenedRows.clear();
  }

  List<List<LicenseParagraph>> _materialize(_PackageLicenseGroup group) {
    return _materialized.putIfAbsent(group.packageName, () {
      return [
        for (final entry in group.rawEntries)
          entry.paragraphs.toList(growable: false),
      ];
    });
  }

  List<_LicenseDetailRow> flattenedRowsFor(_PackageLicenseGroup group) {
    return _flattenedRows.putIfAbsent(group.packageName, () {
      final entries = _materialize(group);
      final rows = <_LicenseDetailRow>[];
      for (var i = 0; i < entries.length; i++) {
        rows.add(
          _LicenseCardTopRow(entryIndex: i + 1, totalEntries: entries.length),
        );
        final paragraphs = entries[i];
        for (var p = 0; p < paragraphs.length; p++) {
          rows.add(
            _LicenseParagraphRow(
              paragraph: paragraphs[p],
              isFirstInCard: p == 0,
            ),
          );
        }
        rows.add(
          _LicenseCardBottomRow(hasSpacingBelow: i < entries.length - 1),
        );
      }
      return rows;
    });
  }

  String plainTextFor(_PackageLicenseGroup group) {
    final entries = _materialize(group);
    final buffer = StringBuffer();
    for (var i = 0; i < entries.length; i++) {
      if (i > 0) buffer.writeln('\n---\n');
      for (final p in entries[i]) {
        buffer.writeln(p.text);
      }
    }
    return buffer.toString().trim();
  }
}

sealed class _LicenseDetailRow {
  const _LicenseDetailRow();
}

final class _LicenseCardTopRow extends _LicenseDetailRow {
  final int entryIndex;
  final int totalEntries;

  const _LicenseCardTopRow({
    required this.entryIndex,
    required this.totalEntries,
  });
}

final class _LicenseParagraphRow extends _LicenseDetailRow {
  final LicenseParagraph paragraph;
  final bool isFirstInCard;

  const _LicenseParagraphRow({
    required this.paragraph,
    required this.isFirstInCard,
  });
}

final class _LicenseCardBottomRow extends _LicenseDetailRow {
  final bool hasSpacingBelow;

  const _LicenseCardBottomRow({required this.hasSpacingBelow});
}

class _LicensesDetailHeader extends StatelessWidget {
  final bool isNarrow;
  final _PackageLicenseGroup? group;
  final VoidCallback onBack;
  final ValueChanged<_PackageLicenseGroup> onCopy;

  const _LicensesDetailHeader({
    required this.isNarrow,
    required this.group,
    required this.onBack,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final activeGroup = group;

    if (isNarrow) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.sm,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AppIconButton(
              icon: Icons.arrow_back_rounded,
              size: 32,
              iconSize: 18,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.outlined,
              tooltip: l10n.aboutOpenLicenses,
              onPressed: onBack,
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AppTextSwap(
                    text: activeGroup?.packageName ?? l10n.aboutOpenLicenses,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    distance: AppMotionDistances.micro,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                  if (activeGroup != null) ...[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      l10n.licensesEntryCount(activeGroup.entryCount),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (activeGroup != null) ...[
              const SizedBox(width: AppSpacing.sm),
              AppIconButton(
                icon: Icons.content_copy_rounded,
                size: 32,
                iconSize: 16,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.licensesCopyAll,
                onPressed: () => onCopy(activeGroup),
              ),
            ],
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xxl,
        AppSpacing.lg,
        AppSpacing.xxl,
        AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: AppTextSwap(
                    text: activeGroup?.packageName ?? l10n.aboutOpenLicenses,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    distance: AppMotionDistances.micro,
                    enableBlur: false,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                if (activeGroup != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    l10n.licensesEntryCount(activeGroup.entryCount),
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.textMuted,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (activeGroup != null) ...[
            const SizedBox(width: AppSpacing.sm),
            AppActionButton(
              label: l10n.licensesCopyAll,
              icon: Icons.content_copy_rounded,
              variant: AppActionButtonVariant.tonal,
              onPressed: () => onCopy(activeGroup),
            ),
          ],
        ],
      ),
    );
  }
}

class _LicensesDetailPanel extends StatelessWidget {
  final bool isNarrow;
  final bool isLoading;
  final bool hasLoadError;
  final _PackageLicenseGroup? group;
  final List<_LicenseDetailRow>? rows;
  final ScrollController scrollController;
  final Widget emptyOrErrorState;
  final VoidCallback onBack;
  final ValueChanged<_PackageLicenseGroup> onCopy;

  const _LicensesDetailPanel({
    required this.isNarrow,
    required this.isLoading,
    required this.hasLoadError,
    required this.group,
    required this.rows,
    required this.scrollController,
    required this.emptyOrErrorState,
    required this.onBack,
    required this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    final activeRows = rows;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LicensesDetailHeader(
          isNarrow: isNarrow,
          group: group,
          onBack: onBack,
          onCopy: onCopy,
        ),
        Expanded(
          child: Stack(
            children: [
              if (isLoading)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                    vertical: AppSpacing.md,
                  ),
                  child: const Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppSkeletonBox(width: 220, height: 18),
                      SizedBox(height: AppSpacing.md),
                      AppSkeletonBox(height: 12),
                      SizedBox(height: AppSpacing.sm),
                      AppSkeletonBox(height: 12),
                      SizedBox(height: AppSpacing.sm),
                      AppSkeletonBox(width: 280, height: 12),
                    ],
                  ),
                )
              else if (hasLoadError || group == null || activeRows == null)
                emptyOrErrorState
              else
                ZoomSafeScrollableSelection(
                  controller: scrollController,
                  child: ListView.builder(
                    controller: scrollController,
                    padding: EdgeInsets.fromLTRB(
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.md,
                      isNarrow ? AppSpacing.lg : AppSpacing.xxl,
                      AppSpacing.xxl,
                    ),
                    itemCount: activeRows.length,
                    itemBuilder: (context, index) => ZoomSafeSelectableItem(
                      child: _VirtualizedLicenseDetailItem(
                        row: activeRows[index],
                      ),
                    ),
                  ),
                ),
              const Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: AppEdgeScrim.smooth(
                  side: AppEdgeScrimSide.top,
                  height: AppEdgeScrim.heightMd,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _VirtualizedLicenseDetailItem extends StatelessWidget {
  final _LicenseDetailRow row;

  const _VirtualizedLicenseDetailItem({required this.row});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final side = context.surfaceBorderSide;

    return switch (row) {
      _LicenseCardTopRow(
        entryIndex: final entryIndex,
        totalEntries: final totalEntries,
      ) =>
        Container(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            totalEntries > 1 ? AppSpacing.smMd : 0,
          ),
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppRadius.lg),
            ),
            border: Border(top: side, left: side, right: side),
          ),
          child: totalEntries > 1
              ? Row(
                  children: [
                    Text(
                      '#$entryIndex',
                      style: AppTheme.monoStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: colors.textMuted,
                      ),
                    ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      _LicenseParagraphRow(
        paragraph: final paragraph,
        isFirstInCard: final isFirstInCard,
      ) =>
        _buildParagraphRow(
          context,
          paragraph,
          isFirstInCard: isFirstInCard,
          side: side,
        ),
      _LicenseCardBottomRow(hasSpacingBelow: final hasSpacingBelow) => Padding(
        padding: EdgeInsets.only(bottom: hasSpacingBelow ? AppSpacing.md : 0),
        child: Container(
          height: AppSpacing.lg,
          decoration: BoxDecoration(
            color: colors.elevatedBackground,
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(AppRadius.lg),
            ),
            border: Border(bottom: side, left: side, right: side),
          ),
        ),
      ),
    };
  }

  Widget _buildParagraphRow(
    BuildContext context,
    LicenseParagraph paragraph, {
    required bool isFirstInCard,
    required BorderSide side,
  }) {
    final colors = context.colors;
    final isCentered = paragraph.indent == LicenseParagraph.centeredIndent;
    final indentFactor = paragraph.indent > 0
        ? paragraph.indent.clamp(0, 4)
        : 0;

    return Container(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg + indentFactor * AppSpacing.md,
        isFirstInCard ? 0 : AppSpacing.sm,
        AppSpacing.lg,
        0,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        border: Border(left: side, right: side),
      ),
      child: Text(
        paragraph.text,
        textAlign: isCentered ? TextAlign.center : TextAlign.start,
        style: TextStyle(
          fontSize: isCentered ? 13 : 12.5,
          height: 1.6,
          fontWeight: isCentered ? FontWeight.w600 : FontWeight.w400,
          color: isCentered ? colors.textPrimary : colors.textSecondary,
        ),
      ),
    );
  }
}
