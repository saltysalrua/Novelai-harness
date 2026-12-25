part of '../models_settings_tab.dart';

/// 1. 供应商快捷选择条（一键切换 + 新建）
class _ProviderSelectionSection extends StatelessWidget {
  final ModelsSettingsDraft draft;
  final VoidCallback onAddProvider;
  final ValueChanged<String> onSwitchProvider;

  const _ProviderSelectionSection({
    required this.draft,
    required this.onAddProvider,
    required this.onSwitchProvider,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.settingsSectionProviderSelection,
          trailing: AppActionButton(
            icon: Icons.add_rounded,
            label: l10n.settingsNewProviderButton,
            height: SettingsMetrics.toolbarHeight,
            onPressed: onAddProvider,
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: draft.providers.map((p) {
            final isSelected = p.id == draft.selectedProviderId;
            if (!isSelected) {
              return _ProviderPill(
                name: p.name,
                modelCount: p.models.length,
                isSelected: false,
                onTap: () => onSwitchProvider(p.id),
              );
            }
            return ValueListenableBuilder<TextEditingValue>(
              valueListenable: draft.nameController,
              builder: (context, value, _) {
                final liveName = value.text.trim().isEmpty
                    ? l10n.settingsCustomProviderDefaultName
                    : value.text.trim();
                return _ProviderPill(
                  name: liveName,
                  modelCount: p.models.length,
                  isSelected: true,
                  onTap: () {},
                );
              },
            );
          }).toList(),
        ),
      ],
    );
  }
}

/// 2. 当前供应商信息与连接配置卡片
class _ProviderProfileSection extends StatelessWidget {
  final ModelsSettingsDraft draft;
  final VoidCallback onDeleteProvider;
  final ValueChanged<LlmProtocol> onProtocolChanged;
  final ValueChanged<ThinkingParamFormat> onThinkingFormatChanged;
  final ValueChanged<bool> onStreamingChanged;
  final ValueChanged<bool> onPromptToolUseChanged;
  final ValueChanged<LlmCacheConfig> onDefaultCacheChanged;
  final VoidCallback onSyncAllCache;

  const _ProviderProfileSection({
    required this.draft,
    required this.onDeleteProvider,
    required this.onProtocolChanged,
    required this.onThinkingFormatChanged,
    required this.onStreamingChanged,
    required this.onPromptToolUseChanged,
    required this.onDefaultCacheChanged,
    required this.onSyncAllCache,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.settingsSectionProviderProfile,
          trailing: draft.providers.length > 1
              ? AppIconButton(
                  icon: Icons.delete_outline_rounded,
                  iconSize: 17,
                  size: SettingsMetrics.toolbarHeight,
                  variant: AppIconButtonVariant.ghost,
                  iconColor: colors.error,
                  tooltip: l10n.settingsDeleteCurrentProviderTooltip,
                  onPressed: onDeleteProvider,
                )
              : null,
        ),
        AppCard(
          padding: const EdgeInsets.all(16),
          radius: AppRadius.lg,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final twoCol = constraints.maxWidth >= 480;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _ProviderConnectionFields(
                    draft: draft,
                    twoCol: twoCol,
                    onProtocolChanged: onProtocolChanged,
                  ),
                  const SizedBox(height: 8),
                  _EndpointPreviewBar(
                    baseUrlController: draft.baseUrlController,
                    protocol: draft.protocol,
                  ),
                  const SizedBox(height: 12),
                  _ProviderBehaviorRow(
                    draft: draft,
                    twoCol: twoCol,
                    onThinkingFormatChanged: onThinkingFormatChanged,
                    onStreamingChanged: onStreamingChanged,
                    onPromptToolUseChanged: onPromptToolUseChanged,
                  ),
                  const SizedBox(height: 12),
                  _ProviderDefaultCacheSection(
                    draft: draft,
                    onDefaultCacheChanged: onDefaultCacheChanged,
                    onSyncAllCache: onSyncAllCache,
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ProviderConnectionFields extends StatelessWidget {
  final ModelsSettingsDraft draft;
  final bool twoCol;
  final ValueChanged<LlmProtocol> onProtocolChanged;

  const _ProviderConnectionFields({
    required this.draft,
    required this.twoCol,
    required this.onProtocolChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final nameField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsFieldLabel(label: l10n.settingsProviderName),
        const SizedBox(height: 6),
        SettingsTextField(
          controller: draft.nameController,
          hintText: l10n.settingsProviderNameHint,
        ),
      ],
    );
    final keyField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsFieldLabel(label: l10n.settingsLlmApiKeyTitle),
        const SizedBox(height: 6),
        SettingsKeyField(
          controller: draft.apiKeyController,
          hintText: 'sk-...',
          width: null,
        ),
      ],
    );
    final urlField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsFieldLabel(label: l10n.settingsApiEndpointAndProtocol),
        const SizedBox(height: 6),
        SettingsTextField(
          controller: draft.baseUrlController,
          hintText: 'https://api.deepseek.com/v1',
          monospace: true,
        ),
      ],
    );
    final protocolSelect = AppDropdown<LlmProtocol>(
      value: draft.protocol,
      height: SettingsMetrics.controlHeight,
      isExpanded: true,
      items: LlmProtocol.values
          .map(
            (protocol) => AppDropdownItem(
              value: protocol,
              label: llmProtocolLabelOf(l10n, protocol),
            ),
          )
          .toList(),
      onChanged: onProtocolChanged,
    );

    if (twoCol) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: nameField),
              const SizedBox(width: 12),
              Expanded(child: keyField),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(flex: 6, child: urlField),
              const SizedBox(width: 12),
              Expanded(flex: 4, child: protocolSelect),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        nameField,
        const SizedBox(height: 10),
        keyField,
        const SizedBox(height: 10),
        urlField,
        const SizedBox(height: 8),
        protocolSelect,
      ],
    );
  }
}

/// 完整接口地址实时预览条（局部监听，零表单重建）
class _EndpointPreviewBar extends StatelessWidget {
  final TextEditingController baseUrlController;
  final LlmProtocol protocol;

  const _EndpointPreviewBar({
    required this.baseUrlController,
    required this.protocol,
  });

  static String _calculateFullEndpoint(
    String baseUrl,
    LlmProtocol protocol,
    String emptyLabel,
  ) {
    var base = baseUrl.trim();
    if (base.isEmpty) return emptyLabel;
    if (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    final path = protocol.defaultPath;
    if (base.endsWith(path)) return base;
    return '$base$path';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return ListenableBuilder(
      listenable: baseUrlController,
      builder: (context, _) {
        final hasUrl = baseUrlController.text.trim().isNotEmpty;
        final fullEndpoint = _calculateFullEndpoint(
          baseUrlController.text,
          protocol,
          l10n.settingsEndpointUrlNotConfigured,
        );
        return SettingsSoftContainer(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Icon(Icons.link_rounded, size: 14, color: colors.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.settingsFullEndpoint(fullEndpoint),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontFamily: 'monospace',
                    color: colors.textSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (hasUrl)
                AppTactileSurface(
                  tier: AppTactileTier.micro,
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: fullEndpoint));
                    showAppToast(
                      context,
                      message: l10n.settingsEndpointCopied,
                      tone: AppToastTone.success,
                      duration: const Duration(milliseconds: 1400),
                    );
                  },
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  padding: const EdgeInsets.all(4),
                  semanticButton: true,
                  child: Icon(
                    Icons.copy_rounded,
                    size: 13,
                    color: colors.textMuted,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _ProviderBehaviorRow extends StatelessWidget {
  final ModelsSettingsDraft draft;
  final bool twoCol;
  final ValueChanged<ThinkingParamFormat> onThinkingFormatChanged;
  final ValueChanged<bool> onStreamingChanged;
  final ValueChanged<bool> onPromptToolUseChanged;

  const _ProviderBehaviorRow({
    required this.draft,
    required this.twoCol,
    required this.onThinkingFormatChanged,
    required this.onStreamingChanged,
    required this.onPromptToolUseChanged,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final thinkingField = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsFieldLabel(label: l10n.settingsThinkingParamFormat),
        const SizedBox(height: 6),
        AppDropdown<ThinkingParamFormat>(
          value: draft.thinkingParamFormat,
          height: SettingsMetrics.controlHeight,
          isExpanded: true,
          items: ThinkingParamFormat.values
              .map(
                (f) => AppDropdownItem(
                  value: f,
                  label: thinkingParamFormatLabelOf(l10n, f),
                ),
              )
              .toList(),
          onChanged: onThinkingFormatChanged,
        ),
      ],
    );

    final behaviorToggles = SettingsSoftContainer(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: twoCol
          ? Row(
              children: [
                Expanded(
                  child: _InlineSwitchItem(
                    key: const ValueKey('streaming_toggle'),
                    label: l10n.settingsStreaming,
                    value: draft.streaming,
                    onChanged: onStreamingChanged,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _InlineSwitchItem(
                    key: const ValueKey('prompt_tool_use_toggle'),
                    label: l10n.settingsPromptToolUse,
                    value: draft.promptToolUse,
                    onChanged: onPromptToolUseChanged,
                  ),
                ),
              ],
            )
          : Column(
              children: [
                _InlineSwitchItem(
                  key: const ValueKey('streaming_toggle'),
                  label: l10n.settingsStreaming,
                  value: draft.streaming,
                  onChanged: onStreamingChanged,
                ),
                const SizedBox(height: 8),
                _InlineSwitchItem(
                  key: const ValueKey('prompt_tool_use_toggle'),
                  label: l10n.settingsPromptToolUse,
                  value: draft.promptToolUse,
                  onChanged: onPromptToolUseChanged,
                ),
              ],
            ),
    );

    if (twoCol) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(flex: 4, child: thinkingField),
          const SizedBox(width: 12),
          Expanded(
            flex: 6,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SettingsFieldLabel(label: l10n.settingsSectionProviderBehavior),
                const SizedBox(height: 6),
                behaviorToggles,
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        thinkingField,
        const SizedBox(height: 10),
        SettingsFieldLabel(label: l10n.settingsSectionProviderBehavior),
        const SizedBox(height: 6),
        behaviorToggles,
      ],
    );
  }
}

/// 供应商默认提示词缓存配置与差异同步提示
class _ProviderDefaultCacheSection extends StatelessWidget {
  final ModelsSettingsDraft draft;
  final ValueChanged<LlmCacheConfig> onDefaultCacheChanged;
  final VoidCallback onSyncAllCache;

  const _ProviderDefaultCacheSection({
    required this.draft,
    required this.onDefaultCacheChanged,
    required this.onSyncAllCache,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final totalModels = draft.currentProvider.models.length;
    final divergentCount = draft.divergentCacheModelCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsFieldLabel(
          label: l10n.settingsProviderDefaultCache,
          trailing: totalModels > 0 && divergentCount == 0
              ? Text(
                  l10n.settingsProviderCacheAllSynced(totalModels),
                  style: TextStyle(fontSize: 11, color: colors.textMuted),
                )
              : null,
        ),
        const SizedBox(height: 6),
        ModelCacheSettings(
          value: draft.defaultCacheConfig,
          embedded: true,
          onChanged: onDefaultCacheChanged,
        ),
        AppPanelReveal(
          visible: divergentCount > 0,
          enableBlur: false,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.primaryTint.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.sync_problem_rounded,
                    size: 15,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.settingsProviderCacheDivergedHint(divergentCount),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  AppActionButton(
                    label: l10n.settingsProviderCacheSyncAll,
                    icon: Icons.done_all_rounded,
                    iconSize: 14,
                    height: SettingsMetrics.toolbarHeight,
                    variant: AppActionButtonVariant.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    onPressed: onSyncAllCache,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 3. 当前供应商模型列表标题栏与在线拉取状态条
class _ModelsListHeaderSection extends StatelessWidget {
  final bool isFetchingModels;
  final bool showStatusBanner;
  final bool cachedFetchSuccess;
  final String cachedFetchStatus;
  final int fetchErrorShakeTrigger;
  final VoidCallback onFetchOnline;
  final VoidCallback onAddModel;

  const _ModelsListHeaderSection({
    required this.isFetchingModels,
    required this.showStatusBanner,
    required this.cachedFetchSuccess,
    required this.cachedFetchStatus,
    required this.fetchErrorShakeTrigger,
    required this.onFetchOnline,
    required this.onAddModel,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(
          title: l10n.settingsSectionModels,
          trailing: AppControlFlow(
            children: [
              AppActionButton(
                icon: Icons.cloud_download_outlined,
                label: isFetchingModels
                    ? l10n.settingsFetchingModels
                    : l10n.settingsFetchModelsOnline,
                iconSize: 14,
                height: SettingsMetrics.toolbarHeight,
                isLoading: isFetchingModels,
                onPressed: isFetchingModels ? null : onFetchOnline,
              ),
              AppActionButton(
                icon: Icons.add_rounded,
                label: l10n.settingsAddModel,
                iconSize: 14,
                height: SettingsMetrics.toolbarHeight,
                onPressed: onAddModel,
              ),
            ],
          ),
        ),
        AppPanelReveal(
          visible: showStatusBanner,
          enableBlur: false,
          child: AppErrorShake(
            trigger: fetchErrorShakeTrigger,
            child: Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isFetchingModels
                    ? colors.primaryTint
                    : (cachedFetchSuccess
                          ? colors.success.withValues(alpha: 0.1)
                          : colors.errorSurface),
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
                children: [
                  if (isFetchingModels) ...[
                    const AppMatrixDotLoader(
                      dotSize: 2.0,
                      gap: 1.5,
                      variant: AppMatrixDotVariant.scan,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppShimmerText(
                        text: l10n.settingsFetchingModels,
                        style: TextStyle(fontSize: 12, color: colors.primary),
                      ),
                    ),
                  ] else ...[
                    if (cachedFetchSuccess)
                      AppSuccessCheck(
                        key: ValueKey<String>('ok_$cachedFetchStatus'),
                        size: 14,
                        color: colors.success,
                      )
                    else
                      Icon(
                        Icons.error_outline_rounded,
                        size: 14,
                        color: colors.error,
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        cachedFetchStatus,
                        style: TextStyle(
                          fontSize: 12,
                          color: cachedFetchSuccess
                              ? colors.success
                              : colors.error,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
