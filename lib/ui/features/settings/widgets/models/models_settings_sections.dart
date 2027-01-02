part of '../models_settings_tab.dart';

/// 二级页：供应商设置（宽窄双端主从分栏、移动端切换抽屉与顶层页面路由）
extension _ModelsProvidersSectionExt on _ModelsSettingsTabState {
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
      builder: (sheetContext) => SettingsSwitchBottomSheet<LlmProviderConfig>(
        items: providers,
        isSelected: (provider) => provider.id == _draft.selectedProviderId,
        searchHintText: l10n.settingsSearchProviderHint,
        matchesQuery: (provider, query) =>
            provider.name.toLowerCase().contains(query),
        titleOf: (provider) => provider.name,
        itemConstraints: const BoxConstraints(minHeight: 42),
        trailingBuilder: (context, provider, isSelected) {
          final sheetColors = context.colors;
          return Text(
            l10n.settingsProviderModelCount(provider.models.length),
            style: AppTheme.monoStyle(
              fontSize: 12,
              color: isSelected ? sheetColors.primary : sheetColors.textMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
        },
        onSelect: (provider) {
          Navigator.of(sheetContext).pop();
          _mutateState(
            () => _draft.switchProvider(
              provider.id,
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
                borderColor: context.surfaceBorderColor,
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
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  0,
                  hPad,
                  SettingsPageMetrics.bottomScrollPadding,
                ),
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
                  SettingsMasterRail(
                    title: l10n.inpaintProvider,
                    newButtonLabel: l10n.commonNew,
                    onAddNew: () => _addNewProvider(l10n),
                    topMargin: topPad,
                    itemCount: _draft.providers.length,
                    itemBuilder: (context, index) {
                      final provider = _draft.providers[index];
                      final isSelected =
                          provider.id == _draft.selectedProviderId;
                      Widget buildCount(bool selected) => Text(
                        '${provider.models.length}',
                        style: AppTheme.monoStyle(
                          fontSize: 11,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: selected ? colors.primary : colors.textMuted,
                        ),
                      );
                      if (!isSelected) {
                        return SettingsMasterRailRow(
                          title: provider.name,
                          isSelected: false,
                          trailing: buildCount(false),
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
                          return SettingsMasterRailRow(
                            title: liveName,
                            isSelected: true,
                            trailing: buildCount(true),
                            onTap: () {},
                          );
                        },
                      );
                    },
                  ),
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
                    variant: AppIconButtonVariant.outlined,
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
