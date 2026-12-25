part of '../drawing_settings_tab.dart';

/// 1. NovelAI 服务与保护区块：凭证、流式预览与 Opus 免点数保护就近聚合
class _NovelAiSection extends StatefulWidget {
  final DrawingSettingsDraft draft;

  const _NovelAiSection({required this.draft});

  @override
  State<_NovelAiSection> createState() => _NovelAiSectionState();
}

class _NovelAiSectionState extends State<_NovelAiSection>
    with SettingsDraftMutateMixin<_NovelAiSection> {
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
        AppSectionHeader(title: l10n.settingsSectionNovelaiService),
        AppSettingTile(
          title: l10n.settingsApiKeyTitle,
          control: SettingsKeyField(
            controller: _draft.naiKeyController,
            hintText: 'pst-...',
            fillColor: colors.cardBackground,
          ),
        ),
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
    final selected = await FilePicker.platform.getDirectoryPath();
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
