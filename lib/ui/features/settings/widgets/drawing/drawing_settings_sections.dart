part of '../drawing_settings_tab.dart';

/// 1. NovelAI 服务与保护区块：多 Key 管理、一键体力点数拉取、流式预览与 Opus 免点数保护就近聚合
class _NovelAiSection extends StatefulWidget {
  final DrawingSettingsDraft draft;
  final SettingsController controller;

  const _NovelAiSection({required this.draft, required this.controller});

  @override
  State<_NovelAiSection> createState() => _NovelAiSectionState();
}

class _NovelAiSectionState extends State<_NovelAiSection>
    with SettingsDraftMutateMixin<_NovelAiSection> {
  DrawingSettingsDraft get _draft => widget.draft;
  int _fetchEpoch = 0;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  Future<void> _fetchAllAccountInfos() async {
    final targets = [
      for (final entry in _draft.naiKeyEntries)
        if (entry.keyController.text.trim().isNotEmpty)
          (id: entry.id, apiKey: entry.keyController.text.trim()),
    ];
    if (targets.isEmpty) return;

    final epoch = ++_fetchEpoch;
    setState(() {
      _draft.isFetchingAllNaiAccounts = true;
      for (final target in targets) {
        _draft.naiAccountStatuses[target.id] = const NovelAiKeyAccountStatus(
          isLoading: true,
        );
      }
    });

    try {
      await Future.wait(
        targets.map((target) async {
          try {
            final info = await widget.controller.fetchNovelAiAccountInfo(
              target.apiKey,
            );
            if (!mounted || epoch != _fetchEpoch) return;
            setState(() {
              _draft.naiAccountStatuses[target.id] = NovelAiKeyAccountStatus(
                info: info,
              );
            });
          } catch (e) {
            if (!mounted || epoch != _fetchEpoch) return;
            setState(() {
              _draft.naiAccountStatuses[target.id] = NovelAiKeyAccountStatus(
                error: '$e',
              );
            });
          }
        }),
      );
    } finally {
      if (mounted && epoch == _fetchEpoch) {
        setState(() => _draft.isFetchingAllNaiAccounts = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ListenableBuilder(
          listenable: _draft.naiKeysRevision,
          builder: (context, _) {
            final entries = _draft.naiKeyEntries;
            final hasAnyKey = entries.any(
              (e) => e.keyController.text.trim().isNotEmpty,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppSectionHeader(
                  title: l10n.settingsSectionNovelaiService,
                  trailing: Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: [
                      AppActionButton(
                        key: const Key('settings_fetch_all_nai_keys_button'),
                        icon: Icons.refresh_rounded,
                        label: l10n.settingsFetchAllAccountInfo,
                        height: SettingsMetrics.toolbarHeight,
                        isLoading: _draft.isFetchingAllNaiAccounts,
                        onPressed: hasAnyKey ? _fetchAllAccountInfos : null,
                      ),
                      AppActionButton(
                        key: const Key('settings_add_nai_key_button'),
                        icon: Icons.add_rounded,
                        label: l10n.settingsAddApiKey,
                        height: SettingsMetrics.toolbarHeight,
                        onPressed: () => setState(_draft.addNaiKey),
                      ),
                    ],
                  ),
                ),
                for (var i = 0; i < entries.length; i++) ...[
                  _NovelAiKeyItemCard(
                    key: ValueKey('nai_key_card_${entries[i].id}'),
                    entry: entries[i],
                    index: i,
                    isActive: entries[i].id == _draft.activeNaiKeyId,
                    canDelete: entries.length > 1,
                    accountStatus: _draft.naiAccountStatuses[entries[i].id],
                    onSelectActive: () => setState(
                      () => _draft.selectActiveNaiKey(entries[i].id),
                    ),
                    onDelete: () =>
                        setState(() => _draft.removeNaiKey(entries[i].id)),
                  ),
                  if (i < entries.length - 1)
                    const SizedBox(height: AppSpacing.sm),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.xs),
        AppSettingTile.switchTile(
          title: l10n.settingsStreamPreviewTitle,
          value: _draft.enableStreamPreview,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableStreamPreview = val),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionProtection),
        AppSettingTile.switchTile(
          title: l10n.settingsOpusTitle,
          value: _draft.opusFreeMode,
          onChanged: (val) => mutateDraft(() => _draft.opusFreeMode = val),
        ),
      ],
    );
  }
}

/// 单个 NovelAI API Key 卡片：支持切换激活、备注名编辑、密钥显隐、点数体力展示与删除
class _NovelAiKeyItemCard extends StatelessWidget {
  final NovelAiKeyDraftEntry entry;
  final int index;
  final bool isActive;
  final bool canDelete;
  final NovelAiKeyAccountStatus? accountStatus;
  final VoidCallback onSelectActive;
  final VoidCallback onDelete;

  const _NovelAiKeyItemCard({
    super.key,
    required this.entry,
    required this.index,
    required this.isActive,
    required this.canDelete,
    required this.accountStatus,
    required this.onSelectActive,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    // 选中/未选中两端统一使用完全不透明实色，避免半透明与不透明间 Color.lerp 插值发灰闪烁
    final cardBg = isActive
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.06),
            colors.elevatedBackground,
          )
        : colors.elevatedBackground;
    final cardBorder = isActive
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.45),
            colors.borderSubtle,
          )
        : colors.borderSubtle;

    final radioIndicator = _ActiveKeyRadioButton(
      isActive: isActive,
      tooltip: isActive
          ? l10n.settingsApiKeyActiveBadge
          : l10n.settingsApiKeySetActiveTooltip,
      onTap: onSelectActive,
    );

    final nameField = SettingsTextField(
      controller: entry.nameController,
      hintText:
          '${l10n.settingsApiKeyDefaultLabel(index + 1)} / ${l10n.settingsApiKeyNameHint}',
      fillColor: colors.cardBackground,
    );

    final keyField = SettingsKeyField(
      controller: entry.keyController,
      hintText: 'pst-...',
      fillColor: colors.cardBackground,
    );

    final deleteButton = canDelete
        ? AppIconButton(
            icon: Icons.delete_outline_rounded,
            size: SettingsMetrics.controlHeight,
            iconSize: 16,
            variant: AppIconButtonVariant.ghost,
            iconColor: colors.error,
            tooltip: l10n.settingsApiKeyDeleteTooltip,
            onPressed: onDelete,
          )
        : null;

    final status = accountStatus;

    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      padding: const EdgeInsets.all(AppSpacing.sm + 2),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: cardBorder),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isNarrow = constraints.maxWidth < 520;
          final statusLeftInset = isNarrow ? 0.0 : 34.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isNarrow) ...[
                Row(
                  children: [
                    radioIndicator,
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: nameField),
                    if (deleteButton != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      deleteButton,
                    ],
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                keyField,
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    radioIndicator,
                    const SizedBox(width: AppSpacing.xs),
                    SizedBox(width: 156, child: nameField),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(child: keyField),
                    if (deleteButton != null) ...[
                      const SizedBox(width: AppSpacing.xs),
                      deleteButton,
                    ],
                  ],
                ),
              AppPanelReveal(
                visible: status != null,
                enableBlur: false,
                child: status == null
                    ? null
                    : Padding(
                        padding: EdgeInsets.only(
                          left: statusLeftInset,
                          top: AppSpacing.xs + 2,
                        ),
                        child: _NovelAiKeyAccountMetaRow(status: status),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 单个 Key 激活态单选按钮：支持悬停反馈、胶囊焦点环与无障碍按钮/选中语义
class _ActiveKeyRadioButton extends StatefulWidget {
  final bool isActive;
  final String tooltip;
  final VoidCallback onTap;

  const _ActiveKeyRadioButton({
    required this.isActive,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_ActiveKeyRadioButton> createState() => _ActiveKeyRadioButtonState();
}

class _ActiveKeyRadioButtonState extends State<_ActiveKeyRadioButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final fillColor = widget.isActive
        ? colors.primary
        : _hovered
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.08),
            colors.cardBackground,
          )
        : colors.cardBackground;
    final borderColor = widget.isActive
        ? colors.primary
        : _hovered
        ? colors.primary.withValues(alpha: 0.65)
        : colors.borderHover;

    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AppTactilePressable(
          tier: AppTactileTier.button,
          hapticTier: AppHapticTier.selection,
          focusBorderRadius: BorderRadius.circular(AppRadius.pill),
          semanticLabel: widget.tooltip,
          semanticButton: true,
          semanticSelected: widget.isActive,
          onTap: widget.onTap,
          child: SizedBox(
            width: 30,
            height: 30,
            child: Center(
              child: AnimatedContainer(
                duration: AppMotion.resolveDuration(
                  context,
                  AppMotionDurations.quick,
                ),
                curve: AppMotionCurves.smoothOut,
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fillColor,
                  border: Border.all(color: borderColor, width: 1.5),
                ),
                child: widget.isActive
                    ? Icon(
                        Icons.check_rounded,
                        size: 12,
                        color: colors.onPrimary,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单个 Key 卡片底部的点数与 V5 体力状态行
class _NovelAiKeyAccountMetaRow extends StatelessWidget {
  final NovelAiKeyAccountStatus status;

  const _NovelAiKeyAccountMetaRow({required this.status});

  Widget _buildLoadedContent(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final info = status.info;
    if (info != null) {
      final percent = (info.staminaPercent / 100.0).clamp(0.0, 1.0);
      final staminaColor = info.staminaPercent >= 80
          ? colors.success
          : info.staminaPercent >= 30
          ? colors.warning
          : colors.error;
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppBadge(
            label: info.tierName,
            shape: AppBadgeShape.rounded,
            variant: AppBadgeVariant.primary,
            fontSize: 10.5,
          ),
          Text(
            '${info.totalAnlas} Anlas',
            style: TextStyle(
              fontSize: 11.5,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
              color: colors.textPrimary,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                l10n.v5Stamina,
                style: TextStyle(fontSize: 11, color: colors.textSecondary),
              ),
              const SizedBox(width: 6),
              SizedBox(
                width: 42,
                child: AppProgressBar(
                  value: percent,
                  color: staminaColor,
                  backgroundColor: colors.borderDefault.withValues(alpha: 0.6),
                  height: 4,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${info.staminaPercent.toStringAsFixed(0)}%',
                style: TextStyle(
                  fontSize: 11.5,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w600,
                  color: staminaColor,
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (status.isLoading) {
      return const SizedBox.shrink();
    }

    return Text(
      status.error?.isNotEmpty == true
          ? '${l10n.settingsApiKeyFetchFailed}: ${status.error}'
          : l10n.settingsApiKeyFetchFailed,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 11.5, color: colors.error),
    );
  }

  @override
  Widget build(BuildContext context) {
    const skeleton = Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        AppSkeletonBox(width: 44, height: 20, radius: AppRadius.sm),
        AppSkeletonBox(width: 68, height: 14, radius: AppRadius.sm),
        AppSkeletonBox(width: 96, height: 14, radius: AppRadius.sm),
      ],
    );

    return AppSkeletonReveal(
      isLoaded: !status.isLoading,
      enableBlur: false,
      skeleton: skeleton,
      child: _buildLoadedContent(context),
    );
  }
}

/// 2. 出厂默认生图参数区块
class _DefaultGenerationSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _DefaultGenerationSection({required this.draft});

  @override
  State<_DefaultGenerationSection> createState() =>
      _DefaultGenerationSectionState();
}

class _DefaultGenerationSectionState extends State<_DefaultGenerationSection>
    with SettingsDraftMutateMixin<_DefaultGenerationSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionModelAndSampler),
        AppSettingTile(
          title: l10n.settingsDefaultModelTitle,
          control: AppDropdown.simple(
            value: _draft.model,
            items: NaiModel.values,
            labelOf: (m) => m.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (m) => mutateDraft(() => _draft.model = m),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultSamplerTitle,
          control: AppDropdown.simple(
            value: _draft.sampler,
            items: NaiSampler.values,
            labelOf: (s) => s.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (s) => mutateDraft(() => _draft.sampler = s),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultNoiseScheduleTitle,
          control: AppDropdown.simple(
            value: _draft.noiseSchedule,
            items: NoiseSchedule.values,
            labelOf: (n) => n.label,
            width: SettingsMetrics.dropdownWidth,
            height: SettingsMetrics.controlHeight,
            onChanged: (n) => mutateDraft(() => _draft.noiseSchedule = n),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        AppSectionHeader(title: l10n.settingsSectionDefaultStepsAndScale),
        AppSettingTile(
          title: l10n.settingsDefaultStepsTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider.integer(
            value: _draft.steps,
            min: 1,
            max: 50,
            onChanged: (v) => mutateDraft(() => _draft.steps = v),
          ),
        ),
        AppSettingTile(
          title: l10n.settingsDefaultScaleTitle,
          control: const SizedBox.shrink(),
          bottomChild: AppNumberSlider(
            value: _draft.scale,
            min: 1.0,
            max: 20.0,
            fractionDigits: 1,
            step: 0.5,
            onChanged: (v) => mutateDraft(() => _draft.scale = v),
          ),
        ),
      ],
    );
  }
}

/// 3. ComfyUI 本地/局域网桥接区块
class _ComfyUiSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _ComfyUiSection({required this.draft});

  @override
  State<_ComfyUiSection> createState() => _ComfyUiSectionState();
}

class _ComfyUiSectionState extends State<_ComfyUiSection>
    with SettingsDraftMutateMixin<_ComfyUiSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionComfy),
        AppSettingTile.switchTile(
          title: l10n.settingsComfyEnabledTitle,
          value: _draft.comfyUiEnabled,
          onChanged: (val) => mutateDraft(() => _draft.comfyUiEnabled = val),
        ),
        AppPanelReveal(
          visible: _draft.comfyUiEnabled,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: Column(
              children: [
                AppSettingTile(
                  title: l10n.settingsComfyBaseUrlTitle,
                  control: SettingsTextField(
                    controller: _draft.comfyBaseUrlController,
                    hintText: l10n.settingsComfyBaseUrlHint,
                    maxWidth: SettingsMetrics.fieldWidth,
                    fillColor: colors.cardBackground,
                  ),
                ),
                AppSettingTile(
                  title: l10n.settingsComfyNodeIdsTitle,
                  control: const SizedBox.shrink(),
                  bottomChild: Row(
                    children: [
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyPromptNodeController,
                          hintText: l10n.settingsComfyPromptNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyResolutionNodeController,
                          hintText: l10n.settingsComfyResolutionNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: SettingsTextField(
                          controller: _draft.comfyParamsNodeController,
                          hintText: l10n.settingsComfyParamsNodeHint,
                          fillColor: colors.cardBackground,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 4. Windows RTX 本地放大区块
class _RtxUpscaleSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _RtxUpscaleSection({required this.draft});

  @override
  State<_RtxUpscaleSection> createState() => _RtxUpscaleSectionState();
}

class _RtxUpscaleSectionState extends State<_RtxUpscaleSection>
    with SettingsDraftMutateMixin<_RtxUpscaleSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.canvasActionRtxUpscale),
        AppSettingTile(
          title: l10n.settingsRtxScaleTitle,
          control: SettingsSegmentedControl<int>(
            selectedValue: _draft.rtxUpscaleScale == 4 ? 4 : 2,
            items: const [
              AppSegmentedItem(value: 2, label: '2×'),
              AppSegmentedItem(value: 4, label: '4×'),
            ],
            onValueChanged: (scale) =>
                mutateDraft(() => _draft.rtxUpscaleScale = scale),
          ),
        ),
      ],
    );
  }
}

/// 5. 图片存储与导出区块 (独立分段，不依赖具体生图后端)
class _ImageStorageSection extends StatefulWidget {
  final DrawingSettingsDraft draft;
  final SettingsController controller;

  const _ImageStorageSection({required this.draft, required this.controller});

  @override
  State<_ImageStorageSection> createState() => _ImageStorageSectionState();
}

class _ImageStorageSectionState extends State<_ImageStorageSection>
    with SettingsDraftMutateMixin<_ImageStorageSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void initState() {
    super.initState();
    _refreshExportFolderName();
  }

  Future<void> _refreshExportFolderName() async {
    if (!widget.controller.isMediaStoreSupported ||
        _draft.androidExportTreeUri.isEmpty) {
      return;
    }
    try {
      final info = await widget.controller.verifyExportDirectory(
        _draft.androidExportTreeUri,
      );
      if (!mounted) return;
      setState(() {
        _draft.androidExportFolderName = info?.name ?? '';
        if (info == null) _draft.androidExportTreeUri = '';
      });
    } catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'Settings',
        operation: 'verifyExportDirectory',
        error: e,
        stackTrace: st,
      );
    }
  }

  Future<void> _pickDirectory() async {
    final selected = await widget.controller.pickLocalDirectory();
    if (selected != null && selected.isNotEmpty && mounted) {
      setState(() => _draft.saveDirController.text = selected);
    }
  }

  Future<void> _pickExportFolder() async {
    if (!widget.controller.isMediaStoreSupported) return;
    try {
      final info = await widget.controller.pickExportDirectory();
      if (!mounted || info == null) return;
      mutateDraft(() {
        _draft.androidExportTreeUri = info.uri;
        _draft.androidExportFolderName = info.name;
      });
    } on MediaStoreException {
      if (mounted) {
        setState(() => _draft.androidExportFolderName = '');
      }
    }
  }

  Future<void> _clearExportFolder() async {
    mutateDraft(() {
      _draft.androidExportTreeUri = '';
      _draft.androidExportFolderName = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final isAndroid =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionImageStorage),
        AppSettingTile(
          title: l10n.settingsSaveDirTitle,
          subtitle: isAndroid ? l10n.settingsAndroidSaveDirSubtitle : null,
          control: SettingsInputActionRow(
            controller: _draft.saveDirController,
            hintText: l10n.settingsSaveDirHint,
            readOnly: isAndroid,
            fillColor: isAndroid ? null : colors.cardBackground,
            showAction: !isAndroid,
            actionIcon: Icons.folder_open_rounded,
            actionLabel: l10n.settingsChooseButton,
            onActionPressed: _pickDirectory,
          ),
        ),
        if (isAndroid)
          AppSettingTile(
            title: l10n.settingsExportFolderTitle,
            subtitle: _draft.androidExportTreeUri.isEmpty
                ? l10n.settingsExportFolderNone
                : l10n.settingsExportFolderSelected(
                    _draft.androidExportFolderName,
                  ),
            control: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppActionButton(
                  icon: Icons.folder_open_rounded,
                  label: l10n.settingsChooseButton,
                  height: SettingsMetrics.controlHeight,
                  onPressed: _pickExportFolder,
                ),
                if (_draft.androidExportTreeUri.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppActionButton(
                    icon: Icons.close_rounded,
                    label: l10n.settingsExportFolderClear,
                    height: SettingsMetrics.controlHeight,
                    onPressed: _clearExportFolder,
                  ),
                ],
              ],
            ),
          ),
        ValueListenableBuilder<TextEditingValue>(
          valueListenable: _draft.saveTemplateController,
          builder: (context, value, child) => ImageSaveTemplateSettings(
            controller: _draft.saveTemplateController,
            preview: _draft.saveTemplatePreview,
            error: _draft.saveTemplateError,
            onInsertMacro: _draft.insertSaveMacro,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsAutoSaveTitle,
          value: _draft.autoSaveImages,
          onChanged: (val) => mutateDraft(() => _draft.autoSaveImages = val),
        ),
        if (isAndroid)
          AppSettingTile.switchTile(
            title: l10n.settingsGalleryExportTitle,
            value: _draft.androidGalleryExport,
            onChanged: (val) =>
                mutateDraft(() => _draft.androidGalleryExport = val),
          ),
        AppSettingTile.switchTile(
          title: l10n.settingsImagePersistenceTitle,
          value: _draft.enableImagePersistence,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableImagePersistence = val),
        ),
        AppPanelReveal(
          visible: _draft.enableImagePersistence,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: AppSettingTile(
              title: l10n.settingsMaxImagesTitle,
              control: AppDropdown.simple(
                value:
                    const [
                      20,
                      50,
                      100,
                      200,
                      500,
                    ].contains(_draft.maxPersistentImages)
                    ? _draft.maxPersistentImages
                    : 50,
                items: const [20, 50, 100, 200, 500],
                labelOf: l10n.settingsImageCount,
                width: SettingsMetrics.dropdownWidth,
                height: SettingsMetrics.controlHeight,
                onChanged: (count) =>
                    mutateDraft(() => _draft.maxPersistentImages = count),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
