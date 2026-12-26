part of '../models_settings_tab.dart';

extension _ModelsImageEditSectionExt on _ModelsSettingsTabState {
  /// 跨供应商全局配置：AI 整图编辑绘图模型 (位于当前供应商模型列表下方，避免打断当前供应商上下文)
  Widget _buildImageEditSection(AppLocalizations l10n) {
    final providers = _draft.snapshotProviders(
      l10n.settingsCustomProviderDefaultName,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: AppSpacing.xl),
        AppSectionHeader(title: l10n.settingsSectionImageEdit),
        AppSettingTile(
          title: l10n.settingsImageEditModelTitle,
          control: AppControlFlow(
            alignment: WrapAlignment.end,
            children: [
              AppDropdown<String>(
                value: _draft.imageEditProviderId,
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                items: [
                  AppDropdownItem(
                    value: '',
                    label: l10n.settingsDropdownNotConfigured,
                  ),
                  ...providers.map(
                    (p) => AppDropdownItem(value: p.id, label: p.name),
                  ),
                ],
                onChanged: (val) =>
                    _mutateState(() => _draft.setImageEditProvider(val)),
              ),
              AppDropdown<String>(
                value: _draft.imageEditModelId,
                width: SettingsMetrics.dropdownWidthWide,
                height: SettingsMetrics.controlHeight,
                items: [
                  AppDropdownItem(
                    value: '',
                    label: l10n.settingsDropdownNoModelSelected,
                  ),
                  ..._draft.imageEditProviderModels.map(
                    (m) => AppDropdownItem(value: m.id, label: m.name),
                  ),
                  // 防悬挂兜底：当前选中的模型被改掉能力或删除时仍保留下拉项
                  if (_draft.imageEditModelId.isNotEmpty &&
                      !_draft.imageEditProviderModels.any(
                        (m) => m.id == _draft.imageEditModelId,
                      ))
                    AppDropdownItem(
                      value: _draft.imageEditModelId,
                      label: l10n.settingsImageEditUnrecognizedModel(
                        _draft.imageEditModelId,
                      ),
                    ),
                ],
                onChanged: (val) =>
                    _mutateState(() => _draft.setImageEditModel(val)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModelsTab(BuildContext context) {
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = constraints.maxWidth > 1264
            ? (constraints.maxWidth - 1200) / 2
            : (constraints.maxWidth < 560 ? 16.0 : 32.0);
        return CustomScrollView(
          controller: _scrollController,
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, AppSpacing.lg, hPad, 0),
              sliver: SliverToBoxAdapter(child: _buildHeaderSections(l10n)),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 0),
              sliver: _ModelGridSection(
                key: ValueKey<String>(_draft.selectedProviderId),
                provider: _draft.currentProvider,
                isFetching: _draft.isFetchingModels,
                onSelect: (m) =>
                    _mutateState(() => _draft.setActiveModel(m.id)),
                onEdit: _editModel,
                onDelete: _deleteModel,
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 76),
              sliver: SliverToBoxAdapter(child: _buildImageEditSection(l10n)),
            ),
          ],
        );
      },
    );
  }
}

/// 顶部供应商快捷切换胶囊
class _ProviderPill extends StatelessWidget {
  final String name;
  final int modelCount;
  final bool isSelected;
  final VoidCallback onTap;

  const _ProviderPill({
    required this.name,
    required this.modelCount,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return SettingsSelectionPill(
      label: name,
      isSelected: isSelected,
      leading: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: isSelected
              ? colors.primary
              : colors.textMuted.withValues(alpha: 0.4),
        ),
      ),
      trailing: Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
        decoration: BoxDecoration(
          color: isSelected
              ? colors.primary.withValues(alpha: 0.14)
              : colors.cardBackground,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Text(
          '$modelCount',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: isSelected ? colors.primary : colors.textMuted,
          ),
        ),
      ),
      onTap: onTap,
    );
  }
}

class _InlineSwitchItem extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _InlineSwitchItem({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      semanticLabel: label,
      semanticToggled: value,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(fontSize: 12, color: colors.textPrimary),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          ExcludeSemantics(
            child: AppSwitch(
              value: value,
              onChanged: onChanged,
              semanticLabel: label,
              canRequestFocus: false,
            ),
          ),
        ],
      ),
    );
  }
}

/// 模型网格区：搜索框 + 排序下拉 + 计数 + 虚拟化 SliverGrid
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

  /// 仅显示绘图模型 (图像输出能力) 过滤开关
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

  /// 按搜索词过滤 + 绘图过滤 + 按排序模式整理后的可见模型列表 (带缓存避免无关重建重复排序)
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
    ModelSortMode.imageOutputFirst => Icons.auto_awesome,
    ModelSortMode.defaultOrder => Icons.format_list_bulleted_rounded,
  };

  Widget _buildToolbar(int visibleCount) {
    final colors = context.colors;
    final l10n = context.l10n;
    final total = widget.provider.models.length;

    Widget buildSearch({required bool fillWidth}) => SizedBox(
      width: fillWidth ? double.infinity : 260,
      child: AppSearchField(
        controller: _searchController,
        hintText: l10n.settingsSearchModelHint,
        height: SettingsMetrics.toolbarHeight,
        fontSize: 12,
        debounceDuration: const Duration(milliseconds: 150),
        onChanged: _onSearchChanged,
        onClear: _onSearchClear,
      ),
    );
    final sortDropdown = AppDropdown<ModelSortMode>(
      value: _sortMode,
      variant: AppDropdownVariant.compact,
      width: 164,
      height: SettingsMetrics.toolbarHeight,
      menuWidth: 204,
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
      icon: Icons.auto_awesome,
      iconSize: 13,
      fontSize: 12,
      height: SettingsMetrics.toolbarHeight,
      radius: AppRadius.md,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      label: l10n.settingsFilterImageOnly,
      isSelected: _imageOnly,
      variant: AppToolChipVariant.tinted,
      unselectedBackgroundColor: colors.cardBackground,
      borderColor: colors.borderDefault,
      tooltip: l10n.settingsFilterImageOnlyTooltip,
      onTap: () => setState(() => _imageOnly = !_imageOnly),
    );
    final countText = Text(
      l10n.settingsModelCount(visibleCount, total),
      style: TextStyle(fontSize: 12, color: colors.textMuted),
    );

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth >= 640) {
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
              icon: Icons.search_off_rounded,
              title: l10n.settingsNoMatchingModels(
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
              // 按行虚拟化并自适应内容高度：普通卡片保持紧凑，多徽章折行卡片按行撑开不溢出
              return SliverList.builder(
                addAutomaticKeepAlives: false,
                itemCount: rowCount,
                itemBuilder: (context, rowIndex) {
                  final startIndex = rowIndex * crossAxisCount;
                  return Padding(
                    padding: EdgeInsets.only(
                      bottom: rowIndex < rowCount - 1 ? 10 : 0,
                    ),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var col = 0; col < crossAxisCount; col++) ...[
                            if (col > 0) const SizedBox(width: 10),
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
