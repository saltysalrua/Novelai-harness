part of '../models_settings_tab.dart';

/// 模型总览一级页（供应商入口摘要 + 跨供应商默认模型角色绑定列表）
extension _ModelsOverviewSectionExt on _ModelsSettingsTabState {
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
}
