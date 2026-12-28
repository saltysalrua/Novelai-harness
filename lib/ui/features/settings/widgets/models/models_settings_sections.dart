part of '../models_settings_tab.dart';

extension _ModelsImageEditSectionExt on _ModelsSettingsTabState {
  /// 跨供应商全局配置：AI 整图编辑绘图模型 (仅在直接展示供应商页、无总览页时保底显示)
  Widget _buildImageEditSection(AppLocalizations l10n) {
    final providers = _draft.snapshotProviders(
      l10n.settingsCustomProviderDefaultName,
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: AppSettingGroup(
        title: l10n.settingsSectionImageEdit,
        children: [
          AppSettingTile(
            title: l10n.settingsImageEditModelTitle,
            control: AppControlFlow(
              alignment: WrapAlignment.end,
              children: [
                AppDropdown<String>(
                  value: _draft.imageEditProviderId,
                  variant: AppDropdownVariant.tonal,
                  width: AppFormMetrics.dropdownWidth,
                  height: AppFormMetrics.controlHeight,
                  items: [
                    AppDropdownItem(value: '', label: l10n.commonNotConfigured),
                    ...providers.map(
                      (p) => AppDropdownItem(value: p.id, label: p.name),
                    ),
                  ],
                  onChanged: (val) =>
                      _mutateState(() => _draft.setImageEditProvider(val)),
                ),
                AppDropdown<String>(
                  value: _draft.imageEditModelId,
                  variant: AppDropdownVariant.tonal,
                  width: AppFormMetrics.dropdownWidthWide,
                  height: AppFormMetrics.controlHeight,
                  items: [
                    AppDropdownItem(
                      value: '',
                      label: l10n.settingsDropdownNoModelSelected,
                    ),
                    ..._draft.imageEditProviderModels.map(
                      (m) => AppDropdownItem(value: m.id, label: m.name),
                    ),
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
      ),
    );
  }

  /// 计算角色绑定的「供应商 · 模型」单行摘要
  String _formatModelSummary(
    List<LlmProviderConfig> providers, {
    required String providerId,
    required String modelId,
    required String emptyLabel,
  }) {
    final pid = providerId.trim();
    final mid = modelId.trim();
    if (pid.isEmpty || mid.isEmpty) return emptyLabel;
    final provider = providers.where((p) => p.id == pid).firstOrNull;
    if (provider == null) return emptyLabel;
    final model = provider.models.where((m) => m.id == mid).firstOrNull;
    final modelLabel = model?.name ?? mid;
    return '${provider.name} · $modelLabel';
  }

  /// 一级页：模型总览（统一单行风格的供应商入口 + 与「绘画 → 模型与采样器」同款的默认模型锚定下拉行）
  Widget _buildOverviewView(BuildContext context) {
    final l10n = context.l10n;
    final providers = _draft.snapshotProviders(
      l10n.settingsCustomProviderDefaultName,
    );
    final activeProvider = providers.firstWhere(
      (p) => p.id == _draft.selectedProviderId,
      orElse: () => providers.first,
    );

    final roleItems = <ModelRoleBinding>[
      ModelRoleBinding(
        labelOf: (l) => l.settingsDefaultChatModelTitle,
        getProviderId: () => _draft.selectedProviderId,
        getModelId: () => _draft.currentProvider.activeModelId,
        emptyLabelOf: (l) => l.commonNotConfigured,
        onChanged: (providerId, modelId) {
          if (providerId.isEmpty || modelId.isEmpty) return;
          if (providerId != _draft.selectedProviderId) {
            _draft.switchProvider(
              providerId,
              l10n.settingsCustomProviderDefaultName,
            );
          }
          _draft.setActiveModel(modelId);
        },
      ),
      ModelRoleBinding(
        labelOf: (l) => l.settingsSectionImageEdit,
        getProviderId: () => _draft.imageEditProviderId,
        getModelId: () => _draft.imageEditModelId,
        emptyLabelOf: (l) => l.commonNotConfigured,
        imageModelsOnly: true,
        onChanged: (providerId, modelId) {
          _draft.setImageEditProvider(providerId);
          if (providerId.isNotEmpty) {
            _draft.setImageEditModel(modelId);
          }
        },
      ),
      ...widget.extraRoleBindings,
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final hPad = SettingsPageMetrics.horizontalPadding(
          constraints.maxWidth,
          maxContentWidth: SettingsPageMetrics.compactFormMaxWidth,
        );
        final roleEntries = [
          for (final item in roleItems)
            (
              item: item,
              title: item.labelOf(l10n),
              valueLabel: _formatModelSummary(
                providers,
                providerId: item.getProviderId(),
                modelId: item.getModelId(),
                emptyLabel: item.emptyLabelOf(l10n),
              ),
            ),
        ];
        // 同组所有默认模型行保持一致的单/双行排布，避免窄屏下个别短文本独自变单行造成错乱。
        final groupInnerWidth = math.max(
          0.0,
          constraints.maxWidth - hPad * 2 - AppSpacing.md * 2 - AppSpacing.sm,
        );
        var groupTwoLines = false;
        if (groupInnerWidth < 460) {
          const titleStyle = TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          );
          final valueStyle = AppTheme.monoStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
          );
          for (final entry in roleEntries) {
            final requiredWidth =
                measureSingleLinePopoverTextWidth(
                  context,
                  entry.title,
                  titleStyle,
                ) +
                AppSpacing.md +
                measureSingleLinePopoverTextWidth(
                  context,
                  entry.valueLabel,
                  valueStyle,
                ) +
                AppSpacing.xs +
                16.0;
            if (requiredWidth > groupInnerWidth) {
              groupTwoLines = true;
              break;
            }
          }
        }
        return SingleChildScrollView(
          controller: _overviewScrollController,
          padding: EdgeInsets.fromLTRB(
            hPad,
            AppSpacing.lg,
            hPad,
            SettingsPageMetrics.bottomScrollPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSettingGroup(
                title: l10n.settingsModelsProviderSection,
                children: [
                  AppGroupedRowTile(
                    key: const ValueKey('models_overview_open_providers'),
                    title: l10n.settingsModelsProviderSettings,
                    valueText: l10n.settingsModelsProviderCountSummary(
                      providers.length,
                      activeProvider.name,
                    ),
                    onTap: () => _setShowingProviders(true),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.lg),
              AppSettingGroup(
                title: l10n.settingsModelsDefaultSection,
                children: [
                  for (var i = 0; i < roleEntries.length; i++)
                    () {
                      final entry = roleEntries[i];
                      final item = entry.item;
                      final allowClear = i != 0;
                      return AppPopoverRowTile<
                        ({String providerId, String modelId})
                      >(
                        key: ValueKey('models_overview_role_$i'),
                        title: entry.title,
                        valueLabel: entry.valueLabel,
                        twoLines: groupTwoLines,
                        menuWidthResolver: (anchorContext, anchorWidth) =>
                            _measureRoleModelPickerWidth(
                              anchorContext,
                              providers: providers,
                              imageModelsOnly: item.imageModelsOnly,
                              clearLabel: allowClear
                                  ? item.emptyLabelOf(l10n)
                                  : null,
                              anchorWidth: anchorWidth,
                            ),
                        maxMenuHeight: 420,
                        onSelected: (picked) => _mutateState(
                          () =>
                              item.onChanged(picked.providerId, picked.modelId),
                        ),
                        popoverBuilder: (popoverContext) =>
                            _RoleModelPickerBody(
                              providers: _draft.snapshotProviders(
                                l10n.settingsCustomProviderDefaultName,
                              ),
                              selectedProviderId: item.getProviderId(),
                              selectedModelId: item.getModelId(),
                              clearLabel: allowClear
                                  ? item.emptyLabelOf(l10n)
                                  : null,
                              imageModelsOnly: item.imageModelsOnly,
                              onPick: (providerId, modelId) =>
                                  Navigator.of(
                                    popoverContext,
                                  ).pop<({String providerId, String modelId})>((
                                    providerId: providerId,
                                    modelId: modelId,
                                  )),
                            ),
                      );
                    }(),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  /// 窄屏弹出切换供应商 Bottom Sheet（参考账号切换抽屉：图标标题栏、无块感轻盈行与底部新建动作）
  Future<void> _openProviderPickerSheet() async {
    final l10n = context.l10n;
    final colors = context.colors;
    final providers = _draft.snapshotProviders(
      l10n.settingsCustomProviderDefaultName,
    );
    await showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      maxHeightFactor: 0.65,
      header: Row(
        children: [
          Expanded(
            child: AppIconLabel(
              leading: Icon(
                Icons.hub_outlined,
                size: 17,
                color: colors.primary,
              ),
              label: l10n.settingsSwitchProviderTitle,
              gap: 8,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
          ),
          Text(
            '${providers.length}',
            style: AppTheme.monoStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: colors.textMuted,
            ),
          ),
        ],
      ),
      builder: (sheetContext) => _ProviderSwitchBottomSheet(
        providers: providers,
        selectedProviderId: _draft.selectedProviderId,
        onSelect: (providerId) {
          Navigator.of(sheetContext).pop();
          _mutateState(
            () => _draft.switchProvider(
              providerId,
              l10n.settingsCustomProviderDefaultName,
            ),
          );
        },
        onAddNew: () {
          Navigator.of(sheetContext).pop();
          _addNewProvider(l10n);
        },
      ),
    );
  }

  void _addNewProvider(AppLocalizations l10n) {
    _mutateState(
      () => _draft.addNewProvider(
        defaultName: l10n.settingsNewProviderDefaultName(
          _draft.providers.length + 1,
        ),
        fallbackName: l10n.settingsCustomProviderDefaultName,
      ),
    );
  }

  /// 宽屏左侧无框供应商主轨 (Master Rail)
  Widget _buildDesktopProviderRail(
    BuildContext context, {
    double topMargin = AppSpacing.md,
  }) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Container(
      width: 212,
      margin: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        topMargin,
        0,
        AppSpacing.xxl * 3,
      ),
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        boxShadow: context.shadowSurface,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    l10n.inpaintProvider,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                AppActionButton(
                  icon: Icons.add_rounded,
                  label: l10n.commonNew,
                  iconSize: 13,
                  height: 28,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  variant: AppActionButtonVariant.tonal,
                  onPressed: () => _addNewProvider(l10n),
                ),
              ],
            ),
          ),
          Expanded(
            child: AppScrollFadeEdge(
              scrimColor: colors.elevatedBackground,
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: _draft.providers.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppSpacing.xs),
                itemBuilder: (context, index) {
                  final provider = _draft.providers[index];
                  final isSelected = provider.id == _draft.selectedProviderId;
                  if (!isSelected) {
                    return _ProviderRailRow(
                      name: provider.name,
                      modelCount: provider.models.length,
                      isSelected: false,
                      onTap: () => _mutateState(
                        () => _draft.switchProvider(
                          provider.id,
                          l10n.settingsCustomProviderDefaultName,
                        ),
                      ),
                    );
                  }
                  return ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _draft.nameController,
                    builder: (context, value, _) {
                      final liveName = value.text.trim().isEmpty
                          ? l10n.settingsCustomProviderDefaultName
                          : value.text.trim();
                      return _ProviderRailRow(
                        name: liveName,
                        modelCount: provider.models.length,
                        isSelected: true,
                        onTap: () {},
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 窄屏顶部折叠供应商选择器条 (`当前供应商 · N 个模型 ⌄` + `新建`)
  Widget _buildNarrowProviderSelectorBar(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final current = _draft.currentProvider;

    return Row(
      children: [
        Expanded(
          child: ValueListenableBuilder<TextEditingValue>(
            valueListenable: _draft.nameController,
            builder: (context, value, _) {
              final liveName = value.text.trim().isEmpty
                  ? l10n.settingsCustomProviderDefaultName
                  : value.text.trim();
              return AppTactileSurface(
                key: const ValueKey('models_narrow_provider_selector'),
                tier: AppTactileTier.button,
                onTap: _openProviderPickerSheet,
                borderRadius: BorderRadius.circular(AppRadius.md),
                focusBorderRadius: BorderRadius.circular(AppRadius.md),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                backgroundColor: colors.elevatedBackground,
                hoverColor: colors.mutedBackground,
                boxShadow: context.shadowControl,
                semanticButton: true,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '$liveName · ${l10n.settingsProviderModelCount(current.models.length)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppActionButton(
          icon: Icons.add_rounded,
          label: l10n.commonNew,
          height: 38,
          variant: AppActionButtonVariant.tonal,
          onPressed: () => _addNewProvider(l10n),
        ),
      ],
    );
  }

  /// 二级页：供应商设置（宽屏主从分栏 / 窄屏折叠选择器与底栏）
  Widget _buildProvidersView(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final showInlineProvidersHeader =
        widget.showOverviewFirst && widget.showProvidersHeader;
    final topPad = showInlineProvidersHeader ? AppSpacing.md : AppSpacing.lg;

    return LayoutBuilder(
      builder: (context, constraints) {
        final useMasterDetail = constraints.maxWidth >= 680;
        final hPad = useMasterDetail
            ? AppSpacing.xl
            : (constraints.maxWidth < 560 ? AppSpacing.lg : AppSpacing.xl);

        final detailScroll = CustomScrollView(
          controller: _scrollController,
          slivers: [
            if (!useMasterDetail)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  showInlineProvidersHeader ? AppSpacing.xs : AppSpacing.lg,
                  hPad,
                  AppSpacing.md,
                ),
                sliver: SliverToBoxAdapter(
                  child: _buildNarrowProviderSelectorBar(context),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                hPad,
                useMasterDetail ? topPad : 0,
                hPad,
                0,
              ),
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
            if (!widget.showOverviewFirst)
              SliverPadding(
                padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 76),
                sliver: SliverToBoxAdapter(child: _buildImageEditSection(l10n)),
              )
            else
              const SliverToBoxAdapter(
                child: SizedBox(height: AppSpacing.xxl * 3),
              ),
          ],
        );

        final body = useMasterDetail
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildDesktopProviderRail(context, topMargin: topPad),
                  Expanded(child: detailScroll),
                ],
              )
            : detailScroll;

        if (!showInlineProvidersHeader) {
          return body;
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                useMasterDetail ? AppSpacing.lg : hPad,
                AppSpacing.sm,
                hPad,
                AppSpacing.xs,
              ),
              child: Row(
                children: [
                  AppIconButton(
                    key: const ValueKey('models_providers_back_to_overview'),
                    icon: Icons.arrow_back_rounded,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.tonal,
                    tooltip: l10n.settingsTabModels,
                    onPressed: () => _setShowingProviders(false),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    l10n.settingsModelsProviderSettings,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: body),
          ],
        );
      },
    );
  }

  Widget _buildModelsTab(BuildContext context) {
    if (!widget.showOverviewFirst) {
      return _buildProvidersView(context);
    }
    return AppPageStack(
      index: _showingProviders ? 1 : 0,
      itemCount: 2,
      itemBuilder: (context, index) => index == 0
          ? _buildOverviewView(context)
          : _buildProvidersView(context),
    );
  }
}

/// 桌面左侧无框供应商列表行
class _ProviderRailRow extends StatelessWidget {
  final String name;
  final int modelCount;
  final bool isSelected;
  final VoidCallback onTap;

  const _ProviderRailRow({
    required this.name,
    required this.modelCount,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final radius = BorderRadius.circular(AppRadius.md);
    return AppTactileSurface(
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: radius,
      focusBorderRadius: radius,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.sm,
      ),
      backgroundColor: isSelected ? colors.primaryTint : Colors.transparent,
      hoverColor: isSelected ? colors.primaryTint : colors.cardBackground,
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        children: [
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Text(
            '$modelCount',
            style: TextStyle(
              fontSize: 11,
              fontFamily: AppTheme.monoFontFamily,
              fontFamilyFallback: AppTheme.monoFontFamilyFallback,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: isSelected ? colors.primary : colors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// 窄屏切换供应商底栏 Sheet（对齐账号切换抽屉：轻盈无块感行、柔和主色高亮、按需搜索与底部新建）
class _ProviderSwitchBottomSheet extends StatefulWidget {
  final List<LlmProviderConfig> providers;
  final String selectedProviderId;
  final ValueChanged<String> onSelect;
  final VoidCallback? onAddNew;

  const _ProviderSwitchBottomSheet({
    required this.providers,
    required this.selectedProviderId,
    required this.onSelect,
    this.onAddNew,
  });

  @override
  State<_ProviderSwitchBottomSheet> createState() =>
      _ProviderSwitchBottomSheetState();
}

class _ProviderSwitchBottomSheetState
    extends State<_ProviderSwitchBottomSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final showSearch = widget.providers.length >= 6;
    final filtered = _query.isEmpty
        ? widget.providers
        : widget.providers
              .where((p) => p.name.toLowerCase().contains(_query))
              .toList(growable: false);

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xs,
        AppSpacing.md,
        AppSpacing.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showSearch) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: AppSearchField(
                hintText: l10n.settingsSearchProviderHint,
                debounceDuration: const Duration(milliseconds: 120),
                onChanged: (q) =>
                    setState(() => _query = q.trim().toLowerCase()),
              ),
            ),
          ],
          if (filtered.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xl,
              ),
              child: Text(
                l10n.commonNoMatchingOptions,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
            )
          else
            Flexible(
              child: AppScrollFadeEdge(
                scrimColor: colors.cardBackground,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final provider in filtered)
                        _ProviderSheetOptionRow(
                          provider: provider,
                          isSelected: provider.id == widget.selectedProviderId,
                          onTap: () => widget.onSelect(provider.id),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (widget.onAddNew != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AppTactileSurface(
              tier: AppTactileTier.row,
              hapticTier: AppHapticTier.light,
              onTap: widget.onAddNew,
              backgroundColor: colors.cardBackground,
              hoverColor: colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              semanticButton: true,
              child: AppIconLabel(
                leading: Icon(
                  Icons.add_rounded,
                  size: 16,
                  color: colors.textSecondary,
                ),
                label: l10n.commonNew,
                gap: AppSpacing.sm,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ProviderSheetOptionRow extends StatelessWidget {
  final LlmProviderConfig provider;
  final bool isSelected;
  final VoidCallback onTap;

  const _ProviderSheetOptionRow({
    required this.provider,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final baseBgColor = isSelected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.09),
            colors.cardBackground,
          )
        : colors.cardBackground;
    final hoverBgColor = isSelected
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.14),
            colors.cardBackground,
          )
        : colors.mutedBackground;

    return AppTactileSurface(
      tier: AppTactileTier.row,
      hapticTier: AppHapticTier.selection,
      onTap: onTap,
      backgroundColor: baseBgColor,
      hoverColor: hoverBgColor,
      borderRadius: BorderRadius.circular(AppRadius.md),
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      semanticButton: true,
      semanticSelected: isSelected,
      child: Row(
        children: [
          Expanded(
            child: Text(
              provider.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? colors.primary : colors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            l10n.settingsProviderModelCount(provider.models.length),
            style: AppTheme.monoStyle(
              fontSize: 12,
              color: isSelected ? colors.primary : colors.textMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (isSelected) ...[
            const SizedBox(width: AppSpacing.sm),
            Icon(Icons.check_rounded, size: 15, color: colors.primary),
          ],
        ],
      ),
    );
  }
}

/// 按实际供应商名与模型名长度测算跨供应商模型下拉浮层的贴合宽度。
double _measureRoleModelPickerWidth(
  BuildContext context, {
  required List<LlmProviderConfig> providers,
  required bool imageModelsOnly,
  required String? clearLabel,
  required double anchorWidth,
}) {
  const providerStyle = TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600);
  const modelStyle = TextStyle(fontSize: 13, fontWeight: FontWeight.w600);
  final countStyle = AppTheme.monoStyle(
    fontSize: 11,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  // 外层 padding(16) + 行内左右 padding(24) + 安全缓冲(8)
  const baseChrome = 48.0;
  var widest = 0.0;

  if (clearLabel != null && clearLabel.isNotEmpty) {
    final w =
        measureSingleLinePopoverTextWidth(context, clearLabel, modelStyle) +
        baseChrome +
        26.0;
    if (w > widest) widest = w;
  }

  for (final provider in providers) {
    final eligible =
        !imageModelsOnly || provider.protocol == LlmProtocol.openAiImages
        ? provider.models
        : provider.models.where((m) => m.imageOutput).toList(growable: false);
    if (eligible.isEmpty) continue;

    final headerWidth =
        measureSingleLinePopoverTextWidth(
          context,
          provider.name,
          providerStyle,
        ) +
        measureSingleLinePopoverTextWidth(
          context,
          '${eligible.length}',
          countStyle,
        ) +
        baseChrome +
        AppSpacing.md;
    if (headerWidth > widest) widest = headerWidth;

    for (final model in eligible) {
      var rowWidth =
          measureSingleLinePopoverTextWidth(context, model.name, modelStyle) +
          baseChrome +
          26.0; // 10px gap + 16px check icon
      if (model.isMultimodal) rowWidth += 21.0; // 8px gap + 13px icon
      if (model.supportsThinking) rowWidth += 21.0; // 8px gap + 13px icon
      if (rowWidth > widest) widest = rowWidth;
    }
  }

  final minBound = math.max(anchorWidth, 240.0);
  final maxBound = math.max(minBound, 460.0);
  return widest.clamp(minBound, maxBound).toDouble();
}

/// 跨供应商统一「默认模型」锚定浮层选择器主体（搜索 + 可选清空/跟随项 + 按供应商分组列表）
class _RoleModelPickerBody extends StatefulWidget {
  final List<LlmProviderConfig> providers;
  final String selectedProviderId;
  final String selectedModelId;
  final String? clearLabel;
  final bool imageModelsOnly;
  final void Function(String providerId, String modelId) onPick;

  const _RoleModelPickerBody({
    required this.providers,
    required this.selectedProviderId,
    required this.selectedModelId,
    required this.clearLabel,
    required this.imageModelsOnly,
    required this.onPick,
  });

  @override
  State<_RoleModelPickerBody> createState() => _RoleModelPickerBodyState();
}

class _RoleModelPickerBodyState extends State<_RoleModelPickerBody> {
  String _query = '';

  List<LlmModelConfig> _eligibleModelsOf(LlmProviderConfig provider) {
    if (!widget.imageModelsOnly ||
        provider.protocol == LlmProtocol.openAiImages) {
      return provider.models;
    }
    return provider.models.where((m) => m.imageOutput).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final groups =
        <({LlmProviderConfig provider, List<LlmModelConfig> models})>[
          for (final p in widget.providers)
            () {
              final eligible = _eligibleModelsOf(p);
              final matched =
                  _query.isEmpty || p.name.toLowerCase().contains(_query)
                  ? eligible
                  : eligible
                        .where(
                          (m) =>
                              m.name.toLowerCase().contains(_query) ||
                              m.id.toLowerCase().contains(_query),
                        )
                        .toList(growable: false);
              return (provider: p, models: matched);
            }(),
        ].where((g) => g.models.isNotEmpty).toList(growable: false);

    final isCleared =
        widget.selectedProviderId.trim().isEmpty ||
        widget.selectedModelId.trim().isEmpty;

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.xs,
              AppSpacing.sm,
            ),
            child: AppSearchField(
              hintText: l10n.settingsSearchModelHint,
              debounceDuration: const Duration(milliseconds: 120),
              onChanged: (q) => setState(() => _query = q.trim().toLowerCase()),
            ),
          ),
          if (widget.clearLabel != null && _query.isEmpty) ...[
            AppTactileSurface(
              tier: AppTactileTier.row,
              hapticTier: AppHapticTier.selection,
              onTap: () => widget.onPick('', ''),
              borderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              backgroundColor: isCleared
                  ? Color.alphaBlend(
                      colors.primary.withValues(alpha: 0.09),
                      colors.cardBackground,
                    )
                  : Colors.transparent,
              hoverColor: isCleared
                  ? Color.alphaBlend(
                      colors.primary.withValues(alpha: 0.14),
                      colors.cardBackground,
                    )
                  : colors.mutedBackground,
              semanticButton: true,
              semanticSelected: isCleared,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.clearLabel!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isCleared
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isCleared ? colors.primary : colors.textPrimary,
                      ),
                    ),
                  ),
                  if (isCleared) ...[
                    const SizedBox(width: AppSpacing.sm),
                    Icon(Icons.check_rounded, size: 15, color: colors.primary),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Flexible(
            child: groups.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpacing.xxl,
                    ),
                    child: Center(
                      child: Text(
                        l10n.commonNoMatchingOptions,
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ),
                  )
                : AppScrollFadeEdge(
                    scrimColor: colors.cardBackground,
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (var i = 0; i < groups.length; i++) ...[
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              AppSpacing.md,
                              i == 0 ? AppSpacing.sm : AppSpacing.lg,
                              AppSpacing.md,
                              AppSpacing.sm,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    groups[i].provider.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: colors.textMuted,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.md),
                                Text(
                                  '${groups[i].models.length}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontFamily: AppTheme.monoFontFamily,
                                    fontFamilyFallback:
                                        AppTheme.monoFontFamilyFallback,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                    color: colors.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          for (final model in groups[i].models)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpacing.xs,
                              ),
                              child: () {
                                final isSelected =
                                    groups[i].provider.id ==
                                        widget.selectedProviderId &&
                                    model.id == widget.selectedModelId;
                                return AppTactileSurface(
                                  tier: AppTactileTier.row,
                                  hapticTier: AppHapticTier.selection,
                                  onTap: () => widget.onPick(
                                    groups[i].provider.id,
                                    model.id,
                                  ),
                                  borderRadius: BorderRadius.circular(
                                    AppRadius.md,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm,
                                  ),
                                  backgroundColor: isSelected
                                      ? Color.alphaBlend(
                                          colors.primary.withValues(
                                            alpha: 0.09,
                                          ),
                                          colors.cardBackground,
                                        )
                                      : Colors.transparent,
                                  hoverColor: isSelected
                                      ? Color.alphaBlend(
                                          colors.primary.withValues(
                                            alpha: 0.14,
                                          ),
                                          colors.cardBackground,
                                        )
                                      : colors.mutedBackground,
                                  semanticButton: true,
                                  semanticSelected: isSelected,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          model.name,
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
                                      if (model.isMultimodal) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.visibility_outlined,
                                          size: 13,
                                          color: colors.success,
                                        ),
                                      ],
                                      if (model.supportsThinking) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.psychology_outlined,
                                          size: 13,
                                          color: colors.primary,
                                        ),
                                      ],
                                      if (isSelected) ...[
                                        const SizedBox(width: AppSpacing.sm),
                                        Icon(
                                          Icons.check_rounded,
                                          size: 15,
                                          color: colors.primary,
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              }(),
                            ),
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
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
              style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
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
    ModelSortMode.imageOutputFirst => Icons.auto_awesome,
    ModelSortMode.defaultOrder => Icons.format_list_bulleted_rounded,
  };

  Widget _buildToolbar(int visibleCount) {
    final colors = context.colors;
    final l10n = context.l10n;
    final total = widget.provider.models.length;

    Widget buildSearch({required bool fillWidth}) => SizedBox(
      width: fillWidth ? double.infinity : 240,
      child: AppSearchField(
        controller: _searchController,
        hintText: l10n.settingsSearchModelHint,
        height: AppFormMetrics.toolbarHeight,
        fontSize: 12,
        debounceDuration: const Duration(milliseconds: 150),
        onChanged: _onSearchChanged,
        onClear: _onSearchClear,
      ),
    );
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
      icon: Icons.auto_awesome,
      iconSize: 13,
      fontSize: 12,
      height: AppFormMetrics.toolbarHeight,
      radius: AppRadius.md,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      label: l10n.settingsFilterImageOnly,
      isSelected: _imageOnly,
      variant: AppToolChipVariant.tinted,
      unselectedBackgroundColor: colors.mutedBackground,
      borderColor: Colors.transparent,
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
          if (constraints.maxWidth >= 600) {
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
