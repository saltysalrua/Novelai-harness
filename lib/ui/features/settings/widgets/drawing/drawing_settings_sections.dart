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
  bool _showFetchSuccess = false;
  Timer? _fetchSuccessTimer;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void dispose() {
    _fetchSuccessTimer?.cancel();
    super.dispose();
  }

  Future<void> _fetchAllAccountInfos() async {
    final targets = [
      for (final entry in _draft.naiKeyEntries)
        if (entry.keyController.text.trim().isNotEmpty)
          (id: entry.id, apiKey: entry.keyController.text.trim()),
    ];
    if (targets.isEmpty) return;

    final epoch = ++_fetchEpoch;
    _fetchSuccessTimer?.cancel();
    setState(() {
      _showFetchSuccess = false;
      _draft.isFetchingAllNaiAccounts = true;
      for (final target in targets) {
        _draft.naiAccountStatuses[target.id] = const NovelAiKeyAccountStatus(
          isLoading: true,
        );
      }
    });

    var succeededCount = 0;
    var failedCount = 0;
    try {
      await Future.wait(
        targets.map((target) async {
          try {
            final info = await widget.controller.fetchNovelAiAccountInfo(
              target.apiKey,
            );
            if (!mounted || epoch != _fetchEpoch) return;
            succeededCount++;
            setState(() {
              _draft.naiAccountStatuses[target.id] = NovelAiKeyAccountStatus(
                info: info,
              );
            });
          } catch (e) {
            if (!mounted || epoch != _fetchEpoch) return;
            failedCount++;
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
        final allSucceeded = succeededCount > 0 && failedCount == 0;
        setState(() {
          _draft.isFetchingAllNaiAccounts = false;
          _showFetchSuccess = allSucceeded;
        });
        if (allSucceeded) {
          _fetchSuccessTimer = Timer(const Duration(milliseconds: 1600), () {
            if (!mounted || epoch != _fetchEpoch) return;
            setState(() => _showFetchSuccess = false);
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return ListenableBuilder(
      listenable: _draft.naiKeysRevision,
      builder: (context, _) {
        final entries = _draft.naiKeyEntries;
        final hasAnyKey = entries.any(
          (e) => e.keyController.text.trim().isNotEmpty,
        );
        final trailing = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppAsyncIconButton(
              key: const Key('settings_fetch_all_nai_keys_button'),
              icon: Icons.refresh_rounded,
              size: 30,
              iconSize: 16,
              loadingIndicatorSize: 14,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.outlined,
              isLoading: _draft.isFetchingAllNaiAccounts,
              isSuccess: _showFetchSuccess,
              tooltip: l10n.settingsFetchAllAccountInfo,
              onPressed: hasAnyKey ? _fetchAllAccountInfos : null,
            ),
            const SizedBox(width: AppSpacing.xs),
            AppIconButton(
              key: const Key('settings_add_nai_key_button'),
              icon: Icons.add_rounded,
              size: 30,
              iconSize: 16,
              radius: AppRadius.pill,
              variant: AppIconButtonVariant.outlined,
              backgroundColor: colors.primaryTint,
              iconColor: colors.primary,
              tooltip: l10n.settingsAddApiKey,
              onPressed: () => setState(_draft.addNaiKey),
            ),
          ],
        );

        return AppSettingGroup(
          title: l10n.settingsSectionNovelaiService,
          trailing: trailing,
          spacing: AppSpacing.sm,
          children: [
            for (var i = 0; i < entries.length; i++)
              _NovelAiKeyItemCard(
                key: ValueKey('nai_key_card_${entries[i].id}'),
                entry: entries[i],
                index: i,
                isActive: entries[i].id == _draft.activeNaiKeyId,
                canDelete: entries.length > 1,
                accountStatus: _draft.naiAccountStatuses[entries[i].id],
                onSelectActive: () =>
                    setState(() => _draft.selectActiveNaiKey(entries[i].id)),
                onDelete: () =>
                    setState(() => _draft.removeNaiKey(entries[i].id)),
              ),
            AppSettingTile.switchTile(
              title: l10n.settingsStreamPreviewTitle,
              value: _draft.enableStreamPreview,
              onChanged: (val) =>
                  mutateDraft(() => _draft.enableStreamPreview = val),
            ),
          ],
        );
      },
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

    // 嵌于分组浅底容器内时以清晰卡片底浮起，选中态微微叠加主色淡彩
    final cardBg = isActive
        ? context.tintSurface(colors.primary, alpha: AppOpacity.hoverLight)
        : colors.cardBackground;

    final radioIndicator = _ActiveKeyRadioButton(
      isActive: isActive,
      tooltip: isActive
          ? l10n.settingsApiKeyActiveBadge
          : l10n.settingsApiKeySetActiveTooltip,
      onTap: onSelectActive,
    );

    final nameField = AppTextField(
      controller: entry.nameController,
      hintText:
          '${l10n.settingsApiKeyDefaultLabel(index + 1)} / ${l10n.settingsApiKeyNameHint}',
      outlined: false,
      fillColor: colors.elevatedBackground,
    );

    final keyField = AppKeyField(
      controller: entry.keyController,
      hintText: 'pst-...',
      outlined: false,
      fillColor: colors.elevatedBackground,
    );

    final deleteButton = canDelete
        ? AppIconButton(
            icon: Icons.delete_outline_rounded,
            size: AppFormMetrics.controlHeight,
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
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: context.surfaceBorder,
        boxShadow: context.shadowControl,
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
        ? context.tintSurface(colors.primary, alpha: AppOpacity.tintSubtle)
        : colors.cardBackground;
    final borderColor = widget.isActive
        ? colors.primary
        : _hovered
        ? colors.primary.withValues(alpha: AppOpacity.mutedFill)
        : colors.borderHover;

    return AppTooltip(
      triggerMode: TooltipTriggerMode.longPress,
      message: widget.tooltip,
      excludeFromSemantics: true,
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
            style: AppTheme.monoStyle(
              fontSize: 11.5,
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
              const SizedBox(width: AppSpacing.xsSm),
              SizedBox(
                width: 42,
                child: AppProgressBar(
                  value: percent,
                  color: staminaColor,
                  backgroundColor: colors.borderDefault.withValues(
                    alpha: AppOpacity.mutedHover,
                  ),
                  height: 4,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '${info.staminaPercent.toStringAsFixed(0)}%',
                style: AppTheme.monoStyle(
                  fontSize: 11.5,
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

/// 2A. 保护与模式分组（Opus 免点数保护 + ComfyUI 桥接 + Windows RTX 放大）
class _ProtectionAndModeSection extends StatefulWidget {
  final DrawingSettingsDraft draft;
  final bool showRtxUpscale;

  const _ProtectionAndModeSection({
    required this.draft,
    required this.showRtxUpscale,
  });

  @override
  State<_ProtectionAndModeSection> createState() =>
      _ProtectionAndModeSectionState();
}

class _ProtectionAndModeSectionState extends State<_ProtectionAndModeSection>
    with SettingsDraftMutateMixin<_ProtectionAndModeSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return AppSettingGroup(
      title: l10n.settingsSectionProtection,
      children: [
        AppSettingTile.switchTile(
          title: l10n.settingsOpusTitle,
          value: _draft.opusFreeMode,
          onChanged: (val) => mutateDraft(() => _draft.opusFreeMode = val),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsComfyEnabledTitle,
          value: _draft.comfyUiEnabled,
          onChanged: (val) => mutateDraft(() => _draft.comfyUiEnabled = val),
        ),
        AppPanelReveal(
          visible: _draft.comfyUiEnabled,
          enableBlur: false,
          child: AppNestedGroup(
            child: Column(
              spacing: AppSpacing.xs,
              children: [
                AppSettingTile(
                  title: l10n.settingsComfyBaseUrlTitle,
                  control: AppTextField(
                    controller: _draft.comfyBaseUrlController,
                    hintText: l10n.settingsComfyBaseUrlHint,
                    maxWidth: AppFormMetrics.fieldWidth,
                    fillColor: colors.cardBackground,
                  ),
                ),
                AppSettingTile(
                  title: l10n.settingsComfyNodeIdsTitle,
                  bottomChild: LayoutBuilder(
                    builder: (context, constraints) {
                      final promptField = AppTextField(
                        controller: _draft.comfyPromptNodeController,
                        hintText: l10n.settingsComfyPromptNodeHint,
                        fillColor: colors.cardBackground,
                      );
                      final resolutionField = AppTextField(
                        controller: _draft.comfyResolutionNodeController,
                        hintText: l10n.settingsComfyResolutionNodeHint,
                        fillColor: colors.cardBackground,
                      );
                      final paramsField = AppTextField(
                        controller: _draft.comfyParamsNodeController,
                        hintText: l10n.settingsComfyParamsNodeHint,
                        fillColor: colors.cardBackground,
                      );
                      if (constraints.maxWidth < 420) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            promptField,
                            const SizedBox(height: AppSpacing.sm),
                            resolutionField,
                            const SizedBox(height: AppSpacing.sm),
                            paramsField,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: promptField),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: resolutionField),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(child: paramsField),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.showRtxUpscale)
          AppSettingTile(
            title: l10n.settingsRtxScaleTitle,
            keepInline: true,
            control: AppFormSegmentedControl<int>(
              selectedValue: _draft.rtxUpscaleScale == 4 ? 4 : 2,
              itemPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xs,
              ),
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

/// 2B. 模型与采样器分组（统一收拢在一张柔和圆角卡片内）
class _ModelAndSamplerSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _ModelAndSamplerSection({required this.draft});

  @override
  State<_ModelAndSamplerSection> createState() =>
      _ModelAndSamplerSectionState();
}

class _ModelAndSamplerSectionState extends State<_ModelAndSamplerSection>
    with SettingsDraftMutateMixin<_ModelAndSamplerSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AppSettingGroup(
      title: l10n.settingsSectionModelAndSampler,
      children: [
        AppDropdownRowTile.simple(
          title: l10n.settingsDefaultModelTitle,
          value: _draft.model,
          items: NaiModel.values,
          labelOf: (m) => m.label,
          onChanged: (m) => mutateDraft(() => _draft.model = m),
        ),
        AppDropdownRowTile.simple(
          title: l10n.settingsDefaultSamplerTitle,
          value: _draft.sampler,
          items: NaiSampler.values,
          labelOf: (s) => s.label,
          onChanged: (s) => mutateDraft(() => _draft.sampler = s),
        ),
        AppDropdownRowTile.simple(
          title: l10n.settingsDefaultNoiseScheduleTitle,
          value: _draft.noiseSchedule,
          items: NoiseSchedule.values,
          labelOf: (n) => n.label,
          onChanged: (n) => mutateDraft(() => _draft.noiseSchedule = n),
        ),
      ],
    );
  }
}

/// 3. 默认步数与提示词引导分组（宽屏两列并排，窄屏上下排布）
class _DefaultStepsAndScaleSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _DefaultStepsAndScaleSection({required this.draft});

  @override
  State<_DefaultStepsAndScaleSection> createState() =>
      _DefaultStepsAndScaleSectionState();
}

class _DefaultStepsAndScaleSectionState
    extends State<_DefaultStepsAndScaleSection>
    with SettingsDraftMutateMixin<_DefaultStepsAndScaleSection> {
  DrawingSettingsDraft get _draft => widget.draft;

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final stepsTile = AppSettingTile(
      title: l10n.settingsDefaultStepsTitle,
      bottomChild: AppNumberSlider.integer(
        value: _draft.steps,
        min: 1,
        max: 50,
        onChanged: (v) => mutateDraft(() => _draft.steps = v),
      ),
    );
    final scaleTile = AppSettingTile(
      title: l10n.settingsDefaultScaleTitle,
      bottomChild: AppNumberSlider(
        value: _draft.scale,
        min: 1.0,
        max: 20.0,
        fractionDigits: 1,
        step: 0.5,
        onChanged: (v) => mutateDraft(() => _draft.scale = v),
      ),
    );

    return AppSettingGroup(
      title: l10n.settingsSectionDefaultStepsAndScale,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 560) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: stepsTile),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(child: scaleTile),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                stepsTile,
                const SizedBox(height: AppSpacing.xs),
                scaleTile,
              ],
            );
          },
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
    unawaited(_refreshExportFolderName());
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
    } on MediaStoreException catch (e, st) {
      DiagnosticLogger.logError(
        scope: 'Settings',
        operation: 'pickExportDirectory',
        error: e,
        stackTrace: st,
      );
      if (mounted) {
        setState(() => _draft.androidExportFolderName = '');
        showAppToast(
          context,
          message: context.l10n.settingsExportFolderPickFailed,
          tone: AppToastTone.error,
        );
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

    return AppSettingGroup(
      title: l10n.settingsSectionImageStorage,
      children: [
        AppSettingTile(
          title: l10n.settingsSaveDirTitle,
          subtitle: isAndroid ? l10n.settingsAndroidSaveDirSubtitle : null,
          control: AppInputActionRow(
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
                  height: AppFormMetrics.controlHeight,
                  onPressed: _pickExportFolder,
                ),
                if (_draft.androidExportTreeUri.isNotEmpty) ...[
                  const SizedBox(width: AppSpacing.sm),
                  AppActionButton(
                    icon: Icons.close_rounded,
                    label: l10n.settingsExportFolderClear,
                    height: AppFormMetrics.controlHeight,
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
          child: AppNestedGroup(
            child: AppDropdownRowTile.simple(
              title: l10n.settingsMaxImagesTitle,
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
              onChanged: (count) =>
                  mutateDraft(() => _draft.maxPersistentImages = count),
            ),
          ),
        ),
      ],
    );
  }
}
