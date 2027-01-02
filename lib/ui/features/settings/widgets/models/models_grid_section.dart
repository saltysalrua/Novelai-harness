part of '../models_settings_tab.dart';

/// 模型网格区：搜索框 + 排序下拉 + 计数 + 虚拟化 SliverList
class _ModelGridSection extends StatefulWidget {
  final LlmProviderConfig provider;
  final bool isFetching;
  final ValueChanged<LlmModelConfig> onSelect;
  final ValueChanged<LlmModelConfig> onEdit;
  final ValueChanged<String> onDelete;

  const _ModelGridSection({
    super.key,
    required this.provider,
    required this.isFetching,
    required this.onSelect,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<_ModelGridSection> createState() => _ModelGridSectionState();
}

class _ModelGridSectionState extends State<_ModelGridSection> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  ModelSortMode _sortMode = ModelSortMode.nameAsc;
  bool _imageOnly = false;

  List<LlmModelConfig>? _cachedSourceModels;
  int _cachedSourceLength = -1;
  String? _cachedQuery;
  ModelSortMode? _cachedSortMode;
  bool? _cachedImageOnly;
  List<LlmModelConfig> _cachedVisible = const [];

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String raw) {
    final next = raw.trim().toLowerCase();
    if (next == _searchQuery) return;
    setState(() => _searchQuery = next);
  }

  void _onSearchClear() {
    if (_searchQuery.isEmpty) return;
    setState(() => _searchQuery = '');
  }

  List<LlmModelConfig> get _visibleModels {
    final source = widget.provider.models;
    final query = _searchQuery;
    if (identical(_cachedSourceModels, source) &&
        _cachedSourceLength == source.length &&
        _cachedQuery == query &&
        _cachedSortMode == _sortMode &&
        _cachedImageOnly == _imageOnly) {
      return _cachedVisible;
    }
    var filtered = query.isEmpty
        ? source
        : source.where(
            (m) =>
                m.name.toLowerCase().contains(query) ||
                m.id.toLowerCase().contains(query),
          );
    if (_imageOnly) {
      filtered = filtered.where((m) => m.imageOutput);
    }
    _cachedSourceModels = source;
    _cachedSourceLength = source.length;
    _cachedQuery = query;
    _cachedSortMode = _sortMode;
    _cachedImageOnly = _imageOnly;
    _cachedVisible = sortLlmModels(filtered.toList(), _sortMode);
    return _cachedVisible;
  }

  String _sortModeLabel(AppLocalizations l10n, ModelSortMode mode) =>
      switch (mode) {
        ModelSortMode.nameAsc => l10n.settingsModelSortNameAsc,
        ModelSortMode.nameDesc => l10n.settingsModelSortNameDesc,
        ModelSortMode.contextDesc => l10n.settingsModelSortContextDesc,
        ModelSortMode.maxTokensDesc => l10n.settingsModelSortMaxTokensDesc,
        ModelSortMode.thinkingFirst => l10n.settingsModelSortThinkingFirst,
        ModelSortMode.multimodalFirst => l10n.settingsModelSortMultimodalFirst,
        ModelSortMode.imageOutputFirst =>
          l10n.settingsModelSortImageOutputFirst,
        ModelSortMode.defaultOrder => l10n.settingsModelSortDefault,
      };

  IconData _sortModeIcon(ModelSortMode mode) => switch (mode) {
    ModelSortMode.nameAsc => Icons.sort_by_alpha_rounded,
    ModelSortMode.nameDesc => Icons.sort_by_alpha_rounded,
    ModelSortMode.contextDesc => Icons.straighten_outlined,
    ModelSortMode.maxTokensDesc => Icons.notes_rounded,
    ModelSortMode.thinkingFirst => Icons.psychology_outlined,
    ModelSortMode.multimodalFirst => Icons.visibility_outlined,
    ModelSortMode.imageOutputFirst => Icons.image_outlined,
    ModelSortMode.defaultOrder => Icons.format_list_bulleted_rounded,
  };

  Widget _buildToolbar(int visibleCount) {
    final colors = context.colors;
    final l10n = context.l10n;
    final total = widget.provider.models.length;

    Widget buildSearch({required bool fillWidth}) {
      final field = AppSearchField(
        controller: _searchController,
        hintText: l10n.settingsSearchModelHint,
        height: AppFormMetrics.toolbarHeight,
        fontSize: 12,
        debounceDuration: AppMotionDurations.searchDebounce,
        onChanged: _onSearchChanged,
        onClear: _onSearchClear,
      );
      if (fillWidth) {
        return SizedBox(width: double.infinity, child: field);
      }
      return Flexible(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 240),
          child: field,
        ),
      );
    }

    final sortDropdown = AppDropdown<ModelSortMode>(
      value: _sortMode,
      variant: AppDropdownVariant.tonal,
      width: 158,
      height: AppFormMetrics.toolbarHeight,
      searchable: false,
      items: ModelSortMode.values
          .map(
            (m) => AppDropdownItem(
              value: m,
              icon: _sortModeIcon(m),
              label: _sortModeLabel(l10n, m),
            ),
          )
          .toList(),
      onChanged: (val) => setState(() => _sortMode = val),
    );
    final imageOnlyChip = AppToolChip(
      icon: Icons.image_outlined,
      iconSize: 13,
      fontSize: 12,
      height: AppFormMetrics.toolbarHeight,
      radius: AppRadius.md,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smMd),
      label: l10n.settingsFilterImageOnly,
      isSelected: _imageOnly,
      variant: AppToolChipVariant.tinted,
      unselectedBackgroundColor: colors.mutedBackground,
      tooltip: l10n.settingsFilterImageOnlyTooltip,
      onTap: () => setState(() => _imageOnly = !_imageOnly),
    );
    final countText = Text(
      l10n.settingsModelCount(visibleCount, total),
      style: TextStyle(
        fontSize: 12,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: colors.textMuted,
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 720) {
            return Row(
              children: [
                buildSearch(fillWidth: false),
                const SizedBox(width: AppSpacing.sm),
                sortDropdown,
                const SizedBox(width: AppSpacing.sm),
                imageOnlyChip,
                const Spacer(),
                countText,
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              buildSearch(fillWidth: true),
              const SizedBox(height: AppSpacing.sm),
              AppControlFlow(
                children: [sortDropdown, imageOnlyChip, countText],
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final models = widget.provider.models;

    if (models.isEmpty && widget.isFetching) {
      return SliverLayoutBuilder(
        builder: (context, constraints) {
          final crossAxisCount = (constraints.crossAxisExtent / 276)
              .floor()
              .clamp(1, 8);
          return SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              mainAxisExtent: 98,
            ),
            itemCount: 3,
            itemBuilder: (context, _) =>
                const AppSkeletonBox(height: 98, radius: AppRadius.md),
          );
        },
      );
    }

    if (models.isEmpty) {
      return SliverToBoxAdapter(
        child: AppEmptyState(
          icon: Icons.view_in_ar_outlined,
          title: l10n.settingsNoModelsInProvider,
          isCompact: true,
        ),
      );
    }

    final visible = _visibleModels;
    final canDelete = models.length > 1;

    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(child: _buildToolbar(visible.length)),
        if (visible.isEmpty)
          SliverToBoxAdapter(
            child: AppEmptyState(
              icon: _searchController.text.trim().isEmpty && _imageOnly
                  ? Icons.image_not_supported_outlined
                  : Icons.search_off_rounded,
              title: _searchController.text.trim().isEmpty && _imageOnly
                  ? l10n.settingsNoMatchingImageModels
                  : l10n.settingsNoMatchingModels(
                      _searchController.text.trim(),
                    ),
              isCompact: true,
            ),
          )
        else
          SliverLayoutBuilder(
            builder: (context, constraints) {
              final crossAxisCount = (constraints.crossAxisExtent / 276)
                  .floor()
                  .clamp(1, 8);
              final rowCount = (visible.length / crossAxisCount).ceil();
              return SliverList.builder(
                addAutomaticKeepAlives: false,
                itemCount: rowCount,
                itemBuilder: (context, rowIndex) {
                  final startIndex = rowIndex * crossAxisCount;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: rowIndex < rowCount - 1 ? AppSpacing.smMd : 0,
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < crossAxisCount; col++) ...[
                            if (col > 0) const SizedBox(width: AppSpacing.smMd),
                            Expanded(
                              child: startIndex + col < visible.length
                                  ? ModelCard(
                                      model: visible[startIndex + col],
                                      isSelected:
                                          visible[startIndex + col].id ==
                                          widget.provider.activeModelId,
                                      onSelect: widget.onSelect,
                                      onEdit: widget.onEdit,
                                      onDelete: canDelete
                                          ? () => widget.onDelete(
                                              visible[startIndex + col].id,
                                            )
                                          : null,
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
      ],
    );
  }
}
