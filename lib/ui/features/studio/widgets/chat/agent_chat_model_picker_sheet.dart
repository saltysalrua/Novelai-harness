part of '../agent_chat_input_bar.dart';

/// 只读导览预览：直接复用生产模型 / 预设 / 供应商与思考档位选择器弹层。
class ChatModelThinkingPickerPreview extends StatelessWidget {
  final StudioViewModel viewModel;
  final bool showPresets;

  const ChatModelThinkingPickerPreview({
    super.key,
    required this.viewModel,
    this.showPresets = true,
  });

  @override
  Widget build(BuildContext context) {
    return ExcludeFocus(
      child: IgnorePointer(
        child: _ModelThinkingPickerSheet(
          viewModel: viewModel,
          showPresets: showPresets,
        ),
      ),
    );
  }
}

/// 合并的预设、模型与思考档位选择弹窗：含实时搜索框、可选预设条、思考强度分段控制与模型列表
class _ModelThinkingPickerSheet extends StatefulWidget {
  final StudioViewModel viewModel;
  final bool showPresets;

  const _ModelThinkingPickerSheet({
    required this.viewModel,
    this.showPresets = false,
  });

  @override
  State<_ModelThinkingPickerSheet> createState() =>
      _ModelThinkingPickerSheetState();
}

enum _ChatPickerSection { models, presets }

class _ModelPickerSnapshot {
  final List<LlmProviderConfig> providers;
  final LlmProviderConfig activeProvider;
  final LlmModelConfig activeModel;
  final ThinkingEffort currentEffort;
  final List<ThinkingEffort> availableLevels;
  final List<_PickerPresetItem> presets;
  final String currentPresetId;

  const _ModelPickerSnapshot({
    required this.providers,
    required this.activeProvider,
    required this.activeModel,
    required this.currentEffort,
    required this.availableLevels,
    required this.presets,
    required this.currentPresetId,
  });

  static bool _sameLevels(List<ThinkingEffort> a, List<ThinkingEffort> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static bool _sameProviders(
    List<LlmProviderConfig> a,
    List<LlmProviderConfig> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final pa = a[i];
      final pb = b[i];
      if (identical(pa, pb)) continue;
      if (pa.id != pb.id ||
          pa.name != pb.name ||
          pa.activeModelId != pb.activeModelId ||
          pa.models.length != pb.models.length) {
        return false;
      }
      for (var j = 0; j < pa.models.length; j++) {
        final ma = pa.models[j];
        final mb = pb.models[j];
        if (identical(ma, mb)) continue;
        if (ma.id != mb.id ||
            ma.name != mb.name ||
            ma.isMultimodal != mb.isMultimodal ||
            ma.supportsThinking != mb.supportsThinking ||
            !_sameLevels(
              ma.availableThinkingLevels,
              mb.availableThinkingLevels,
            )) {
          return false;
        }
      }
    }
    return true;
  }

  static bool _samePresets(
    List<_PickerPresetItem> a,
    List<_PickerPresetItem> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! _ModelPickerSnapshot) return false;
    return activeProvider.id == other.activeProvider.id &&
        activeModel.id == other.activeModel.id &&
        activeModel.supportsThinking == other.activeModel.supportsThinking &&
        currentEffort == other.currentEffort &&
        currentPresetId == other.currentPresetId &&
        _sameLevels(availableLevels, other.availableLevels) &&
        _sameProviders(providers, other.providers) &&
        _samePresets(presets, other.presets);
  }

  @override
  int get hashCode => Object.hash(
    activeProvider.id,
    activeModel.id,
    activeModel.supportsThinking,
    currentEffort,
    currentPresetId,
    Object.hashAll(availableLevels),
    providers.length,
    presets.length,
  );
}

class _ModelThinkingPickerSheetState extends State<_ModelThinkingPickerSheet> {
  String _query = '';
  _ChatPickerSection _section = _ChatPickerSection.models;
  String? _selectedProviderId;
  late ValueNotifier<_ModelPickerSnapshot> _snapshotNotifier;

  _ModelPickerSnapshot _readSnapshot() {
    final vm = widget.viewModel;
    final activeProvider = vm.config.activeLlmProvider;
    final activeModel = activeProvider.activeModel;
    return _ModelPickerSnapshot(
      providers: vm.config.llmProviders,
      activeProvider: activeProvider,
      activeModel: activeModel,
      currentEffort: vm.currentThinkingEffort,
      availableLevels: activeModel.availableThinkingLevels,
      presets: [
        for (final preset in vm.presets)
          (id: preset.id, name: preset.name, description: preset.description),
      ],
      currentPresetId: vm.chat.currentPreset.id,
    );
  }

  void _attachListeners(StudioViewModel vm) {
    vm.addListener(_syncSnapshot);
    vm.chat.addListener(_syncSnapshot);
  }

  void _detachListeners(StudioViewModel vm) {
    vm.removeListener(_syncSnapshot);
    vm.chat.removeListener(_syncSnapshot);
  }

  void _syncSnapshot() {
    final next = _readSnapshot();
    if (next != _snapshotNotifier.value) {
      _snapshotNotifier.value = next;
    }
  }

  @override
  void initState() {
    super.initState();
    final initial = _readSnapshot();
    _snapshotNotifier = ValueNotifier<_ModelPickerSnapshot>(initial);
    _selectedProviderId = initial.activeProvider.id;
    _attachListeners(widget.viewModel);
  }

  @override
  void didUpdateWidget(covariant _ModelThinkingPickerSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.viewModel, widget.viewModel)) {
      _detachListeners(oldWidget.viewModel);
      _attachListeners(widget.viewModel);
      final next = _readSnapshot();
      final oldNotifier = _snapshotNotifier;
      _snapshotNotifier = ValueNotifier<_ModelPickerSnapshot>(next);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => oldNotifier.dispose(),
      );
      _selectedProviderId = next.activeProvider.id;
    }
  }

  @override
  void dispose() {
    _detachListeners(widget.viewModel);
    _snapshotNotifier.dispose();
    super.dispose();
  }

  void _handleQueryChanged(String raw) {
    final nextQuery = raw.trim().toLowerCase();
    if (_query == nextQuery) return;
    setState(() {
      _query = nextQuery;
    });
  }

  void _handleProviderFilterChanged(String? providerId) {
    setState(() {
      _selectedProviderId = providerId;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return ValueListenableBuilder<_ModelPickerSnapshot>(
      valueListenable: _snapshotNotifier,
      builder: (context, snapshot, _) {
        final providers = snapshot.providers;
        final activeProvider = snapshot.activeProvider;
        final activeModel = snapshot.activeModel;
        final currentEffort = snapshot.currentEffort;
        final availableLevels = snapshot.availableLevels;
        final presets = snapshot.presets;
        final currentPresetId = snapshot.currentPresetId;
        final showSectionTabs = widget.showPresets && presets.isNotEmpty;
        final isPresetsSection =
            showSectionTabs && _section == _ChatPickerSection.presets;
        final hasMultipleProviders = providers.length > 1;

        final effectiveProviderId = !hasMultipleProviders
            ? activeProvider.id
            : (_selectedProviderId != null &&
                      providers.any((p) => p.id == _selectedProviderId)
                  ? _selectedProviderId
                  : (_selectedProviderId == null ? null : activeProvider.id));

        final LlmProviderConfig? browsingProvider = effectiveProviderId == null
            ? null
            : providers.where((p) => p.id == effectiveProviderId).firstOrNull;

        final targetProviders = browsingProvider != null
            ? <LlmProviderConfig>[browsingProvider]
            : providers;

        final providerGroups = <_PickerProviderGroup>[];
        for (final provider in targetProviders) {
          final providerMatched =
              _query.isNotEmpty && provider.name.toLowerCase().contains(_query);
          final matchedModels = _query.isEmpty || providerMatched
              ? provider.models
              : provider.models
                    .where(
                      (m) =>
                          m.name.toLowerCase().contains(_query) ||
                          m.id.toLowerCase().contains(_query),
                    )
                    .toList();
          if (matchedModels.isNotEmpty) {
            providerGroups.add((provider: provider, models: matchedModels));
          }
        }

        final showGroupHeaders =
            hasMultipleProviders && effectiveProviderId == null;

        // 当用户限定了某个供应商却无匹配结果时，统计其余供应商是否存在匹配模型，供空态一键放宽到「全部」
        var allProvidersMatchCount = 0;
        if (providerGroups.isEmpty &&
            _query.isNotEmpty &&
            effectiveProviderId != null &&
            hasMultipleProviders) {
          for (final provider in providers) {
            if (provider.id == effectiveProviderId) continue;
            final providerMatched = provider.name.toLowerCase().contains(
              _query,
            );
            if (providerMatched) {
              allProvidersMatchCount += provider.models.length;
            } else {
              for (final m in provider.models) {
                if (m.name.toLowerCase().contains(_query) ||
                    m.id.toLowerCase().contains(_query)) {
                  allProvidersMatchCount++;
                }
              }
            }
          }
        }

        final showQuickSwitchProviderBar =
            !isPresetsSection &&
            hasMultipleProviders &&
            _query.isEmpty &&
            browsingProvider != null &&
            browsingProvider.id != activeProvider.id &&
            browsingProvider.models.isNotEmpty;

        final filteredPresets = _query.isEmpty
            ? presets
            : presets
                  .where(
                    (p) =>
                        p.name.toLowerCase().contains(_query) ||
                        p.description.toLowerCase().contains(_query),
                  )
                  .toList();

        final showThinkingFooter =
            !isPresetsSection &&
            activeModel.supportsThinking &&
            availableLevels.isNotEmpty;
        final showProviderDropdown = !isPresetsSection && hasMultipleProviders;

        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.sm,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showSectionTabs) ...[
                    _ModelPickerSectionTabs(
                      section: _section,
                      onSectionChanged: (next) =>
                          setState(() => _section = next),
                      onClose: () => Navigator.of(context).pop(),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: AppSearchField(
                          key: const ValueKey('chat_model_search_field'),
                          hintText: isPresetsSection
                              ? l10n.assistantSegmentPresets
                              : l10n.settingsSearchModelHint,
                          debounceDuration: AppMotionDurations.searchDebounce,
                          onChanged: _handleQueryChanged,
                        ),
                      ),
                      AppPanelReveal(
                        visible: showProviderDropdown,
                        axis: Axis.horizontal,
                        alignment: Alignment.centerRight,
                        openDuration: AppMotionDurations.fast,
                        closeDuration: AppMotionDurations.quick,
                        slideOffset: AppMotionDistances.base,
                        animateSize: true,
                        enableBlur: false,
                        child: showProviderDropdown
                            ? Padding(
                                padding: const EdgeInsets.only(
                                  left: AppSpacing.sm,
                                ),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 118,
                                  ),
                                  child: AppDropdown<String?>(
                                    key: const ValueKey(
                                      'chat_provider_filter_bar',
                                    ),
                                    value: effectiveProviderId,
                                    variant: AppDropdownVariant.tonal,
                                    height: 34,
                                    isExpanded: false,
                                    searchable: providers.length >= 8,
                                    onChanged: _handleProviderFilterChanged,
                                    items: [
                                      AppDropdownItem<String?>(
                                        value: null,
                                        label: l10n.commonAll,
                                      ),
                                      for (final provider in providers)
                                        AppDropdownItem<String?>(
                                          value: provider.id,
                                          label: provider.name,
                                          trailing:
                                              provider.id == activeProvider.id
                                              ? Container(
                                                  width: 6,
                                                  height: 6,
                                                  decoration: BoxDecoration(
                                                    color:
                                                        context.colors.primary,
                                                    shape: BoxShape.circle,
                                                  ),
                                                )
                                              : null,
                                        ),
                                    ],
                                  ),
                                ),
                              )
                            : null,
                      ),
                      if (!showSectionTabs) ...[
                        const SizedBox(width: AppSpacing.xsSm),
                        AppIconButton(
                          icon: Icons.close_rounded,
                          size: 32,
                          iconSize: 16,
                          radius: AppRadius.pill,
                          variant: AppIconButtonVariant.outlined,
                          tooltip: l10n.close,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ],
                  ),
                  AppPanelReveal(
                    visible: showQuickSwitchProviderBar,
                    axis: Axis.vertical,
                    openDuration: AppMotionDurations.fast,
                    closeDuration: AppMotionDurations.quick,
                    slideOffset: AppMotionDistances.base,
                    animateSize: true,
                    enableBlur: false,
                    child: showQuickSwitchProviderBar
                        ? Padding(
                            padding: const EdgeInsets.only(top: AppSpacing.sm),
                            child: _QuickUseProviderRow(
                              provider: browsingProvider,
                              onTap: () => widget.viewModel
                                  .switchActiveProvider(browsingProvider.id),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            ),
            Flexible(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpacing.md,
                  0,
                  AppSpacing.md,
                  showThinkingFooter ? AppSpacing.sm : AppSpacing.md,
                ),
                child: AppPageSideBySide(
                  index: isPresetsSection ? 1 : 0,
                  duration: AppMotionDurations.quick,
                  slideDistance: AppMotionDistances.base,
                  enableBlur: false,
                  child: isPresetsSection
                      ? _ModelPickerPresetList(
                          presets: filteredPresets,
                          currentPresetId: currentPresetId,
                          onSelectPresetId: (id) {
                            for (final preset in widget.viewModel.presets) {
                              if (preset.id == id) {
                                widget.viewModel.selectPreset(preset);
                                return;
                              }
                            }
                          },
                        )
                      : _ModelPickerModelList(
                          groups: providerGroups,
                          activeProviderId: activeProvider.id,
                          activeModelId: activeModel.id,
                          showGroupHeaders: showGroupHeaders,
                          otherProvidersMatchCount: allProvidersMatchCount,
                          onSearchAllProviders: allProvidersMatchCount > 0
                              ? () => _handleProviderFilterChanged(null)
                              : null,
                          onSelectModel: (providerId, modelId) =>
                              widget.viewModel.switchActiveProviderAndModel(
                                providerId,
                                modelId,
                              ),
                        ),
                ),
              ),
            ),
            AppPanelReveal(
              visible: showThinkingFooter,
              axis: Axis.vertical,
              alignment: Alignment.bottomCenter,
              openDuration: AppMotionDurations.fast,
              closeDuration: AppMotionDurations.quick,
              slideOffset: AppMotionDistances.base,
              animateSize: true,
              enableBlur: false,
              child: showThinkingFooter
                  ? _ModelPickerThinkingBar(
                      availableLevels: availableLevels,
                      currentEffort: currentEffort,
                      onEffortChanged: widget.viewModel.setThinkingEffort,
                    )
                  : null,
            ),
          ],
        );
      },
    );
  }
}

class _QuickUseProviderRow extends StatelessWidget {
  final LlmProviderConfig provider;
  final VoidCallback onTap;

  const _QuickUseProviderRow({required this.provider, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final lastModel = provider.activeModel;
    return AppTactileSurface(
      key: ValueKey('chat_provider_quick_use_${provider.id}'),
      tier: AppTactileTier.row,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      focusBorderRadius: BorderRadius.circular(AppRadius.md),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.mdLg / 2,
      ),
      backgroundColor: colors.primaryTint.withValues(
        alpha: AppOpacity.mutedHoverStrong,
      ),
      hoverColor: colors.primaryTint,
      semanticButton: true,
      child: Row(
        children: [
          Icon(Icons.bolt_rounded, size: 14, color: colors.primary),
          const SizedBox(width: AppSpacing.xsSm),
          Expanded(
            child: Text(
              l10n.chatProviderUseLastModel(lastModel.name),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: colors.primary,
              ),
            ),
          ),
          Icon(Icons.arrow_forward_rounded, size: 14, color: colors.primary),
        ],
      ),
    );
  }
}

class _ModelPickerSectionTabs extends StatelessWidget {
  final _ChatPickerSection section;
  final ValueChanged<_ChatPickerSection> onSectionChanged;
  final VoidCallback onClose;

  const _ModelPickerSectionTabs({
    required this.section,
    required this.onSectionChanged,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      children: [
        AppSegmentedCardBar<_ChatPickerSection>(
          key: const ValueKey('chat_preset_selector'),
          items: [
            AppSegmentedItem<_ChatPickerSection>(
              key: const ValueKey('chat_picker_tab_models'),
              value: _ChatPickerSection.models,
              label: l10n.settingsTabModels,
            ),
            AppSegmentedItem<_ChatPickerSection>(
              key: const ValueKey('chat_picker_tab_presets'),
              value: _ChatPickerSection.presets,
              label: l10n.assistantSegmentPresets,
            ),
          ],
          selectedValue: section,
          expand: false,
          radius: AppRadius.md,
          itemPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.mdLg,
            vertical: AppSpacing.smMd / 2,
          ),
          fontSize: 12.5,
          onValueChanged: onSectionChanged,
        ),
        const Spacer(),
        AppIconButton(
          icon: Icons.close_rounded,
          size: 30,
          iconSize: 16,
          radius: AppRadius.pill,
          variant: AppIconButtonVariant.outlined,
          tooltip: l10n.close,
          onPressed: onClose,
        ),
      ],
    );
  }
}

class _ModelPickerThinkingBar extends StatelessWidget {
  final List<ThinkingEffort> availableLevels;
  final ThinkingEffort currentEffort;
  final ValueChanged<ThinkingEffort> onEffortChanged;

  const _ModelPickerThinkingBar({
    required this.availableLevels,
    required this.currentEffort,
    required this.onEffortChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Container(
      key: const ValueKey('chat_thinking_selector'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AppRadius.lg),
        ),
        border: Border(top: context.surfaceBorderSide),
        boxShadow: context.isFlatShadowMode
            ? null
            : AppShadows.upwardPopover(context.themeBrightness),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxWidth = constraints.maxWidth;
          final labelStyle = TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: colors.textSecondary,
          );
          final labelRowWidth =
              15.0 +
              AppSpacing.xs +
              measureSingleLinePopoverTextWidth(
                context,
                l10n.settingsModelThinkingEffort,
                labelStyle,
              );
          final equalStandardWidth = _measureThinkingBarEqualWidth(
            context,
            availableLevels,
            itemHorizontalPadding: AppSpacing.sm,
          );
          final equalMediumWidth = _measureThinkingBarEqualWidth(
            context,
            availableLevels,
            itemHorizontalPadding: AppSpacing.xsSm,
          );
          final equalCompactWidth = _measureThinkingBarEqualWidth(
            context,
            availableLevels,
            itemHorizontalPadding: AppSpacing.xs,
          );
          final inlineAvailableWidth = maxWidth - labelRowWidth - AppSpacing.sm;
          final useStacked =
              availableLevels.length >= 4 ||
              maxWidth < 340 ||
              inlineAvailableWidth < equalStandardWidth;
          final barAvailableWidth = useStacked
              ? maxWidth
              : inlineAvailableWidth;
          // 按实测选项宽度优先保持等宽满铺，仅在连紧凑等宽也放不下时再降级为横向滚动，
          // 避免 5~6 档中文等短标签被误判溢出而缩在左侧留白。
          final double itemHorizontalPadding;
          final bool useScrollable;
          if (equalStandardWidth <= barAvailableWidth) {
            itemHorizontalPadding = AppSpacing.sm;
            useScrollable = false;
          } else if (equalMediumWidth <= barAvailableWidth) {
            itemHorizontalPadding = AppSpacing.xsSm;
            useScrollable = false;
          } else if (equalCompactWidth <= barAvailableWidth) {
            itemHorizontalPadding = AppSpacing.xs;
            useScrollable = false;
          } else {
            itemHorizontalPadding = AppSpacing.sm;
            useScrollable = true;
          }
          final labelRow = AppIconLabel(
            leading: Icon(
              Icons.psychology_outlined,
              size: 15,
              color: colors.primary,
            ),
            label: l10n.settingsModelThinkingEffort,
            style: labelStyle,
          );
          final segmentedBar = AppSegmentedCardBar<ThinkingEffort>(
            items: [
              for (final effort in availableLevels)
                AppSegmentedItem<ThinkingEffort>(
                  value: effort,
                  label: thinkingEffortLabelOf(l10n, effort),
                ),
            ],
            selectedValue: currentEffort,
            expand: !useScrollable,
            scrollable: useScrollable,
            fontSize: 11.5,
            itemPadding: EdgeInsets.symmetric(
              horizontal: itemHorizontalPadding,
              vertical: AppSpacing.smMd / 2,
            ),
            onValueChanged: onEffortChanged,
          );
          if (useStacked) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                labelRow,
                const SizedBox(height: AppSpacing.xs),
                segmentedBar,
              ],
            );
          }
          return Row(
            children: [
              labelRow,
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: segmentedBar),
            ],
          );
        },
      ),
    );
  }
}
