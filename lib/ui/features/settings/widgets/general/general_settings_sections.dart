part of '../general_settings_tab.dart';

/// 3. 图片存储、导出与本地放大区块 (独立于具体生图后端)
class _ImageStorageSection extends StatefulWidget {
  final GeneralSettingsDraft draft;
  final SettingsController controller;

  const _ImageStorageSection({required this.draft, required this.controller});

  @override
  State<_ImageStorageSection> createState() => _ImageStorageSectionState();
}

class _ImageStorageSectionState extends State<_ImageStorageSection>
    with SettingsDraftMutateMixin<_ImageStorageSection> {
  GeneralSettingsDraft get _draft => widget.draft;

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
        scope: 'GeneralSettingsSections',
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
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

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
        if (isWindows) ...[
          const SizedBox(height: AppSpacing.md),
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
      ],
    );
  }
}

/// 4. Danbooru 标签补全与离线词库区块
class _TagAutocompleteSection extends StatefulWidget {
  final GeneralSettingsDraft draft;
  final SettingsController controller;

  const _TagAutocompleteSection({
    required this.draft,
    required this.controller,
  });

  @override
  State<_TagAutocompleteSection> createState() =>
      _TagAutocompleteSectionState();
}

class _TagAutocompleteSectionState extends State<_TagAutocompleteSection>
    with SettingsDraftMutateMixin<_TagAutocompleteSection> {
  GeneralSettingsDraft get _draft => widget.draft;
  TagDictMeta? _dictMeta;
  bool _dictUpdating = false;
  String _dictStatus = '';

  @override
  NotifiableSettingsDraft get settingsDraft => _draft;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshDictInfo());
  }

  Future<void> _refreshDictInfo() async {
    final meta = await widget.controller.loadTagDictionaryMeta();
    if (!mounted) return;
    setState(() => _dictMeta = meta);
  }

  Future<void> _updateDictionary() async {
    if (_dictUpdating) return;
    setState(() {
      _dictUpdating = true;
      _dictStatus = '';
    });
    try {
      final result = await widget.controller.updateTagDictionaryNow(
        onStatus: (stage) {
          if (mounted) setState(() => _dictStatus = stage);
        },
      );
      if (!mounted) return;
      setState(() => _dictStatus = result.message);
      await _refreshDictInfo();
    } catch (e) {
      if (mounted) {
        setState(
          () => _dictStatus = AppLocalizations.of(
            context,
          ).dictUpdateFailed(e.toString()),
        );
      }
    } finally {
      if (mounted) setState(() => _dictUpdating = false);
    }
  }

  String _dictInfoText(AppLocalizations l10n) {
    final count = widget.controller.tagDictionaryCount;
    final meta = _dictMeta;
    if (meta != null) {
      final date = DateFormat('yyyy-MM-dd HH:mm').format(meta.installedAt);
      return l10n.dictOnlineInfo(meta.entryCount, date);
    }
    return count > 0 ? l10n.dictBuiltinInfo(count) : l10n.dictBuiltinLoading;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionTagAutocomplete),
        AppSettingTile.switchTile(
          title: l10n.settingsTagAutocompleteTitle,
          value: _draft.enableTagAutocomplete,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableTagAutocomplete = val),
        ),
        AppPanelReveal(
          visible: _draft.enableTagAutocomplete,
          enableBlur: false,
          child: SettingsNestedGroup(
            child: ValueListenableBuilder<int>(
              valueListenable: _draft.semanticSearch.routeStateVersion,
              builder: (context, _, _) {
                final semanticOn =
                    _draft.semanticSearch.enableAutocompleteOnlineSemantic;
                final usesLocal =
                    _draft.semanticSearch.usesLocalDanbooruVectorRoute;
                return AppSettingTile.switchTile(
                  title: l10n.settingsTagAutocompleteOnlineTitle,
                  subtitle: semanticOn
                      ? (usesLocal
                            ? l10n.settingsTagAutocompleteSemanticRouteLocal
                            : l10n.settingsTagAutocompleteSemanticRouteRemote)
                      : null,
                  value: semanticOn,
                  onChanged: (val) => mutateDraft(
                    () =>
                        _draft.semanticSearch.enableAutocompleteOnlineSemantic =
                            val,
                  ),
                );
              },
            ),
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagTranslationsTitle,
          value: _draft.showTagTranslations,
          onChanged: (val) =>
              mutateDraft(() => _draft.showTagTranslations = val),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsTagColorsTitle,
          value: _draft.showTagCategoryColors,
          onChanged: (val) =>
              mutateDraft(() => _draft.showTagCategoryColors = val),
        ),
        AppSettingTile(
          title: l10n.settingsDictUpdateTitle,
          subtitle: _dictUpdating
              ? (_dictStatus.isNotEmpty ? _dictStatus : _dictInfoText(l10n))
              : (_dictStatus.isNotEmpty ? _dictStatus : _dictInfoText(l10n)),
          control: AppActionButton(
            icon: Icons.cloud_download_rounded,
            label: l10n.settingsDictUpdateNowButton,
            height: SettingsMetrics.controlHeight,
            isLoading: _dictUpdating,
            onPressed: _dictUpdating ? null : _updateDictionary,
          ),
        ),
        AppSettingTile.switchTile(
          title: l10n.settingsDictAutoCheckTitle,
          value: _draft.enableTagDictionaryAutoUpdate,
          onChanged: (val) =>
              mutateDraft(() => _draft.enableTagDictionaryAutoUpdate = val),
        ),
      ],
    );
  }
}

/// 5. ComfyUI 本地/局域网桥接区块
class _ComfyUiSection extends StatefulWidget {
  final GeneralSettingsDraft draft;

  const _ComfyUiSection({required this.draft});

  @override
  State<_ComfyUiSection> createState() => _ComfyUiSectionState();
}

class _ComfyUiSectionState extends State<_ComfyUiSection>
    with SettingsDraftMutateMixin<_ComfyUiSection> {
  GeneralSettingsDraft get _draft => widget.draft;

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

/// 6. 网络搜索区块 (AnySearch)
class _WebSearchSection extends StatelessWidget {
  final GeneralSettingsDraft draft;

  const _WebSearchSection({required this.draft});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AppSectionHeader(title: l10n.settingsSectionWebSearch),
        AppSettingTile(
          title: l10n.settingsAnySearchKeyTitle,
          control: SettingsKeyField(
            controller: draft.anySearchKeyController,
            hintText: 'as_sk-...',
            fillColor: context.colors.cardBackground,
          ),
        ),
      ],
    );
  }
}

/// 存储文本 (#RRGGBB) → Color；null/非法返回 null
Color? _seedColorOf(String? text) {
  final argb = parseSeedColorText(text);
  return argb == null ? null : Color(argb);
}

/// 种子色色块控件 (点击打开取色器)
class _AccentSeedSwatch extends StatelessWidget {
  final Color color;
  final VoidCallback onTap;
  final String? tooltip;

  const _AccentSeedSwatch({
    required this.color,
    required this.onTap,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Tooltip(
      message: tooltip ?? context.l10n.settingsAccentSeed,
      child: AppHoverLift(
        lift: -1.5,
        cursor: SystemMouseCursors.click,
        child: AppTactilePressable(
          tier: AppTactileTier.micro,
          onTap: onTap,
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          semanticButton: true,
          child: AnimatedContainer(
            duration: AppMotion.resolveDuration(
              context,
              AppMotionDurations.quick,
            ),
            curve: AppMotionCurves.smoothOut,
            width: SettingsMetrics.controlHeight,
            height: SettingsMetrics.controlHeight,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: colors.borderDefault),
            ),
            child: Align(
              alignment: Alignment.bottomRight,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: colors.cardBackground,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(color: colors.borderDefault),
                ),
                child: Icon(
                  Icons.colorize,
                  size: 10,
                  color: colors.textSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义背景色行控件：精选预设小色块 + 自定义取色器色块 + 恢复默认按钮
class _BackgroundColorRow extends StatelessWidget {
  final Color currentColor;
  final Color defaultColor;
  final List<Color> presets;
  final bool hasCustomValue;
  final String tooltip;
  final String resetTooltip;
  final ValueChanged<Color> onSelectPreset;
  final VoidCallback onPickCustom;
  final VoidCallback onReset;

  const _BackgroundColorRow({
    required this.currentColor,
    required this.defaultColor,
    required this.presets,
    required this.hasCustomValue,
    required this.tooltip,
    required this.resetTooltip,
    required this.onSelectPreset,
    required this.onPickCustom,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: [
        for (final preset in presets)
          AppTactilePressable(
            tier: AppTactileTier.micro,
            onTap: () => onSelectPreset(preset),
            focusBorderRadius: BorderRadius.circular(AppRadius.sm),
            semanticButton: true,
            semanticSelected: currentColor.toARGB32() == preset.toARGB32(),
            child: AnimatedContainer(
              duration: AppMotion.resolveDuration(
                context,
                AppMotionDurations.quick,
              ),
              curve: AppMotionCurves.smoothOut,
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: preset,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: Border.all(
                  color: currentColor.toARGB32() == preset.toARGB32()
                      ? colors.primary
                      : colors.borderDefault,
                  width: currentColor.toARGB32() == preset.toARGB32()
                      ? 2.0
                      : 1.0,
                ),
              ),
            ),
          ),
        const SizedBox(width: 2),
        _AccentSeedSwatch(
          color: currentColor,
          tooltip: tooltip,
          onTap: onPickCustom,
        ),
        if (hasCustomValue &&
            currentColor.toARGB32() != defaultColor.toARGB32())
          AppIconButton(
            icon: Icons.refresh_rounded,
            size: SettingsMetrics.controlHeight,
            iconSize: 16,
            radius: AppRadius.md,
            variant: AppIconButtonVariant.ghost,
            tooltip: resetTooltip,
            onPressed: onReset,
          ),
      ],
    );
  }
}
