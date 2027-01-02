part of '../open_source_licenses_page.dart';

class _LicensesSidebar extends StatelessWidget {
  final String applicationName;
  final String applicationVersion;
  final int displayedPackageCount;
  final bool isLoading;
  final bool hasLoadError;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClose;
  final Widget packageList;

  const _LicensesSidebar({
    required this.applicationName,
    required this.applicationVersion,
    required this.displayedPackageCount,
    required this.isLoading,
    required this.hasLoadError,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onClose,
    required this.packageList,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.smMd,
            AppSpacing.mdLg,
            AppSpacing.smMd,
            AppSpacing.xsSm,
          ),
          child: _LicensesBackBar(
            title: l10n.aboutOpenLicenses,
            tooltip: l10n.close,
            onTap: onClose,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.md,
            AppSpacing.smMd,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$applicationName $applicationVersion',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.textMuted),
                ),
              ),
              if (!isLoading && !hasLoadError)
                Text(
                  l10n.licensesPackageCount(displayedPackageCount),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.sm,
          ),
          child: AppSearchField(
            controller: searchController,
            focusNode: searchFocusNode,
            hintText: l10n.licensesSearchHint,
            debounceDuration: AppMotionDurations.searchDebounce,
            onChanged: onSearchChanged,
            onClear: () => onSearchChanged(''),
          ),
        ),
        Expanded(child: packageList),
      ],
    );
  }
}

class _LicensesNarrowDirectory extends StatelessWidget {
  final int displayedPackageCount;
  final bool isLoading;
  final bool hasLoadError;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClose;
  final Widget packageList;

  const _LicensesNarrowDirectory({
    required this.displayedPackageCount,
    required this.isLoading,
    required this.hasLoadError,
    required this.searchController,
    required this.searchFocusNode,
    required this.onSearchChanged,
    required this.onClose,
    required this.packageList,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.lg,
            AppSpacing.smMd,
          ),
          child: Row(
            children: [
              AppIconButton(
                icon: Icons.arrow_back_rounded,
                size: 32,
                iconSize: 18,
                radius: AppRadius.pill,
                variant: AppIconButtonVariant.outlined,
                tooltip: l10n.close,
                onPressed: onClose,
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  l10n.aboutOpenLicenses,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: colors.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (!isLoading && !hasLoadError)
                Text(
                  l10n.licensesPackageCount(displayedPackageCount),
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textMuted,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.lg,
            0,
            AppSpacing.lg,
            AppSpacing.sm,
          ),
          child: AppSearchField(
            controller: searchController,
            focusNode: searchFocusNode,
            hintText: l10n.licensesSearchHint,
            debounceDuration: AppMotionDurations.searchDebounce,
            onChanged: onSearchChanged,
            onClear: () => onSearchChanged(''),
          ),
        ),
        Expanded(child: packageList),
      ],
    );
  }
}

class _LicensesEmptyOrErrorState extends StatelessWidget {
  final bool hasLoadError;
  final bool isAllEmpty;
  final bool hasQuery;
  final VoidCallback onRetry;
  final VoidCallback onClearSearch;

  const _LicensesEmptyOrErrorState({
    required this.hasLoadError,
    required this.isAllEmpty,
    required this.hasQuery,
    required this.onRetry,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (hasLoadError) {
      return Center(
        child: AppEmptyState(
          icon: Icons.error_outline_rounded,
          title: l10n.licensesLoadError,
          isCompact: true,
          action: AppActionButton(
            label: l10n.licensesRetry,
            icon: Icons.refresh_rounded,
            variant: AppActionButtonVariant.tonal,
            onPressed: onRetry,
          ),
        ),
      );
    }
    if (isAllEmpty) {
      return Center(
        child: AppEmptyState(
          icon: Icons.description_outlined,
          title: l10n.licensesEmptyList,
          isCompact: true,
        ),
      );
    }
    return Center(
      child: AppEmptyState(
        icon: Icons.search_off_rounded,
        title: l10n.licensesEmptySearch,
        isCompact: true,
        action: hasQuery
            ? AppActionButton(
                label: l10n.licensesClearSearch,
                icon: Icons.close_rounded,
                variant: AppActionButtonVariant.tonal,
                onPressed: onClearSearch,
              )
            : null,
      ),
    );
  }
}

class _LicensesPackageList extends StatelessWidget {
  final bool isLoading;
  final bool hasLoadError;
  final bool isAllEmpty;
  final bool hasQuery;
  final List<_PackageLicenseGroup> filteredGroups;
  final String? activePackageName;
  final bool openDetailOnTap;
  final ScrollController scrollController;
  final double itemExtent;
  final ValueChanged<_PackageLicenseGroup> onSelectGroup;
  final VoidCallback onRetry;
  final VoidCallback onClearSearch;

  const _LicensesPackageList({
    required this.isLoading,
    required this.hasLoadError,
    required this.isAllEmpty,
    required this.hasQuery,
    required this.filteredGroups,
    required this.activePackageName,
    required this.openDetailOnTap,
    required this.scrollController,
    required this.itemExtent,
    required this.onSelectGroup,
    required this.onRetry,
    required this.onClearSearch,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    if (isLoading) {
      return ListView(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        children: [
          for (var i = 0; i < 8; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppSkeletonBox(height: 36, radius: AppRadius.lg),
            ),
        ],
      );
    }

    if (hasLoadError || filteredGroups.isEmpty) {
      return _LicensesEmptyOrErrorState(
        hasLoadError: hasLoadError,
        isAllEmpty: isAllEmpty,
        hasQuery: hasQuery,
        onRetry: onRetry,
        onClearSearch: onClearSearch,
      );
    }

    return Stack(
      children: [
        ListView.builder(
          controller: scrollController,
          itemExtent: itemExtent,
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.smMd,
            AppSpacing.xs,
            AppSpacing.smMd,
            AppSpacing.lg,
          ),
          itemCount: filteredGroups.length,
          itemBuilder: (context, index) {
            final group = filteredGroups[index];
            final isSelected =
                !openDetailOnTap && group.packageName == activePackageName;
            return Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xxs),
              child: AppTactileSurface(
                tier: AppTactileTier.row,
                hapticTier: AppHapticTier.none,
                semanticButton: true,
                semanticSelected: isSelected,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                backgroundColor: isSelected
                    ? colors.primaryTint
                    : Colors.transparent,
                hoverColor: isSelected
                    ? colors.primaryTint
                    : colors.mutedBackground.withValues(
                        alpha: AppOpacity.mutedHover,
                      ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                onTap: () => onSelectGroup(group),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        group.packageName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                          color: isSelected
                              ? colors.primary
                              : colors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xsSm),
                    Text(
                      '${group.entryCount}',
                      style: AppTheme.monoStyle(
                        fontSize: 11,
                        color: isSelected ? colors.primary : colors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AppEdgeScrim.smooth(
            side: AppEdgeScrimSide.top,
            height: AppEdgeScrim.heightXs,
            scrimColor: openDetailOnTap
                ? colors.cardBackground
                : colors.canvasBackground,
          ),
        ),
      ],
    );
  }
}

class _LicensesBackBar extends StatefulWidget {
  final String title;
  final String tooltip;
  final VoidCallback onTap;

  const _LicensesBackBar({
    required this.title,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_LicensesBackBar> createState() => _LicensesBackBarState();
}

class _LicensesBackBarState extends State<_LicensesBackBar> {
  bool _hovered = false;
  int _hoverTrigger = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTooltip(
      message: widget.tooltip,
      child: MouseRegion(
        onEnter: (_) => setState(() {
          _hovered = true;
          _hoverTrigger++;
        }),
        onExit: (_) => setState(() => _hovered = false),
        child: AppTactilePressable(
          tier: AppTactileTier.row,
          hapticTier: AppHapticTier.light,
          focusBorderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.sm,
            ),
            decoration: BoxDecoration(
              color: _hovered
                  ? colors.mutedBackground.withValues(
                      alpha: AppOpacity.mutedHover,
                    )
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppTactileIconMotion(
                  semantic: AppTactileIconSemantic.none,
                  triggerCount: _hoverTrigger,
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 16,
                    color: _hovered ? colors.primary : colors.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
