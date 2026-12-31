part of '../prompt_combo_edit_dialog.dart';

extension _PromptComboEditorRefs on _PromptComboEditDialogState {
  void _importRefsFromCurrentWorkspace() {
    final vm = widget.viewModel;
    final wsPrecise = vm.workbench.preciseReferences;
    final wsVibes = vm.workbench.vibeReferences;
    if (wsPrecise.isEmpty && wsVibes.isEmpty) {
      showAppToast(
        context,
        message: context.l10n.libraryEditWorkspaceRefsEmpty,
        tone: AppToastTone.info,
        duration: AppToastDurations.brief,
      );
      return;
    }
    _mutateState(() {
      for (final ref in wsPrecise) {
        if (ref.imageBytes.isEmpty) continue;
        _preciseRefs.add(
          _DraftPreciseRef(
            id: 'lib_pref_${DateTime.now().microsecondsSinceEpoch}_${++_draftRefSeq}',
            pendingBytes: ref.imageBytes,
            fileName: ref.fileName,
            type: ref.type,
            preferSameOutfit: ref.preferSameOutfit,
            strength: ref.strength,
            fidelity: ref.fidelity,
            informationExtracted: ref.informationExtracted,
            enabled: ref.enabled,
          ),
        );
      }
      for (final vibe in wsVibes) {
        if (!vibe.hasRawImage && vibe.encodingsByModel.isEmpty) continue;
        _vibeRefs.add(
          _DraftVibeRef(
            id: 'lib_vibe_${DateTime.now().microsecondsSinceEpoch}_${++_draftRefSeq}',
            displayName: vibe.displayName,
            sourceType: vibe.sourceType,
            pendingRawBytes: vibe.rawImageBytes,
            pendingThumbBytes: vibe.thumbnailBytes,
            encodingsByModel: Map<String, String>.from(vibe.encodingsByModel),
            encodedInfoExtractedByModel: Map<String, double>.from(
              vibe.encodedInfoExtractedByModel,
            ),
            strength: vibe.strength,
            informationExtracted: vibe.informationExtracted,
            enabled: vibe.enabled,
          ),
        );
      }
    });
    showAppToast(
      context,
      message: context.l10n.libraryEditImportedWorkspaceRefs(
        wsPrecise.length,
        wsVibes.length,
      ),
      tone: AppToastTone.success,
      duration: AppToastDurations.brief,
    );
  }

  Future<void> _pickPreciseRefFiles() async {
    try {
      final files = await widget.viewModel.pickLocalFiles(
        type: PickedFileKind.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp'],
        allowMultiple: true,
        loadBytes: true,
      );
      if (!mounted || files.isEmpty) return;
      final added = <_DraftPreciseRef>[];
      for (final file in files) {
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        added.add(
          _DraftPreciseRef(
            id: 'lib_pref_${DateTime.now().microsecondsSinceEpoch}_${++_draftRefSeq}',
            pendingBytes: bytes,
            fileName: file.name,
            type: _isStyleCategory
                ? NaiPreciseRefType.style
                : NaiPreciseRefType.characterAndStyle,
            preferSameOutfit: !_isStyleCategory,
          ),
        );
      }
      if (!mounted || added.isEmpty) return;
      _mutateState(() => _preciseRefs.addAll(added));
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, message: '$e', tone: AppToastTone.error);
    }
  }

  Future<void> _pickVibeRefFiles() async {
    try {
      final files = await widget.viewModel.pickLocalFiles(
        type: PickedFileKind.custom,
        allowedExtensions: const [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'naiv4vibe',
          'naiv4vibebundle',
        ],
        allowMultiple: true,
        loadBytes: true,
      );
      if (!mounted || files.isEmpty) return;
      final added = <_DraftVibeRef>[];
      for (final file in files) {
        final bytes = file.bytes;
        if (bytes == null || bytes.isEmpty) continue;
        final parsed = await widget.viewModel.workbench.parseImportedVibeFile(
          fileName: file.name,
          bytes: bytes,
          activeModel: widget.viewModel.params.model,
        );
        for (final item in parsed) {
          final ref = item.toReference(
            'lib_vibe_${DateTime.now().microsecondsSinceEpoch}_${++_draftRefSeq}',
          );
          added.add(
            _DraftVibeRef(
              id: ref.id,
              displayName: ref.displayName,
              sourceType: ref.sourceType,
              pendingRawBytes: ref.rawImageBytes,
              pendingThumbBytes: ref.thumbnailBytes,
              encodingsByModel: Map<String, String>.from(ref.encodingsByModel),
              encodedInfoExtractedByModel: Map<String, double>.from(
                ref.encodedInfoExtractedByModel,
              ),
              strength: ref.strength,
              informationExtracted: ref.informationExtracted,
              enabled: ref.enabled,
            ),
          );
        }
      }
      if (!mounted || added.isEmpty) return;
      _mutateState(() => _vibeRefs.addAll(added));
    } catch (e) {
      if (!mounted) return;
      showAppToast(context, message: '$e', tone: AppToastTone.error);
    }
  }

  String _refTypeLabel(BuildContext context, NaiPreciseRefType type) =>
      preciseRefTypeLabelOf(context.l10n, type);

  Widget _buildReferenceGuidesSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    const actionPadding = EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.xs,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FieldLabel(text: l10n.libraryEditFieldReferenceGuides),
            if (_preciseRefs.isNotEmpty || _vibeRefs.isNotEmpty) ...[
              const SizedBox(width: AppSpacing.xsSm),
              Text(
                '${_preciseRefs.length + _vibeRefs.length}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textMuted,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xsSm),
        Wrap(
          spacing: AppSpacing.xsSm,
          runSpacing: AppSpacing.xsSm,
          children: [
            AppActionButton(
              icon: Icons.input_rounded,
              label: l10n.libraryEditImportWorkspaceRefs,
              variant: AppActionButtonVariant.tonal,
              iconSize: 13.5,
              height: 30,
              padding: actionPadding,
              onPressed: _importRefsFromCurrentWorkspace,
            ),
            AppActionButton(
              icon: Icons.style_outlined,
              label: l10n.libraryEditAddPreciseRef,
              variant: AppActionButtonVariant.outlined,
              iconSize: 13.5,
              height: 30,
              padding: actionPadding,
              onPressed: _pickPreciseRefFiles,
            ),
            AppActionButton(
              icon: Icons.auto_awesome_motion_outlined,
              label: l10n.libraryEditAddVibeRef,
              variant: AppActionButtonVariant.outlined,
              iconSize: 13.5,
              height: 30,
              padding: actionPadding,
              onPressed: _pickVibeRefFiles,
            ),
          ],
        ),
        if (_preciseRefs.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          for (var i = 0; i < _preciseRefs.length; i++) ...[
            _buildPreciseDraftRow(context, i, _preciseRefs[i]),
            const SizedBox(height: AppSpacing.xsSm),
          ],
        ],
        if (_vibeRefs.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xs),
          for (var i = 0; i < _vibeRefs.length; i++) ...[
            _buildVibeDraftRow(context, i, _vibeRefs[i]),
            const SizedBox(height: AppSpacing.xsSm),
          ],
        ],
      ],
    );
  }

  Widget _buildPreciseDraftRow(
    BuildContext context,
    int index,
    _DraftPreciseRef draft,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final model = widget.viewModel.params.model;
    final strengthMax = model.supportsPreciseReference
        ? model.preciseReferenceStrengthMax
        : 5.0;
    final supportsFidelity = model.supportsPreciseReferenceFidelity;
    final savedPath = draft.savedPath?.trim();
    final hasThumb =
        draft.pendingBytes != null ||
        (savedPath != null && savedPath.isNotEmpty);

    final notifier = _preciseNotifierFor(draft);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.smMd),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: ValueListenableBuilder<_DraftPreciseRef>(
        valueListenable: notifier,
        builder: (context, liveDraft, _) {
          final liveSupportsFidelity = supportsFidelity;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Container(
                      width: 40,
                      height: 40,
                      color: colors.mutedBackground,
                      child: hasThumb
                          ? AppBoundedImage(
                              bytes: liveDraft.pendingBytes,
                              filePath: liveDraft.pendingBytes == null
                                  ? savedPath
                                  : null,
                              cacheWidth: 96,
                              cacheHeight: 96,
                              fit: BoxFit.cover,
                              filterQuality: FilterQuality.medium,
                              evictOnDispose: false,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.style_outlined,
                                size: 16,
                                color: colors.textMuted,
                              ),
                            )
                          : Icon(
                              Icons.style_outlined,
                              size: 16,
                              color: colors.textMuted,
                            ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  AppBadge.pill(
                    label: l10n.tabReference,
                    variant: AppBadgeVariant.primary,
                    fontSize: 9.5,
                  ),
                  const SizedBox(width: AppSpacing.xsSm),
                  Expanded(
                    child: AppDropdown<NaiPreciseRefType>(
                      value: liveDraft.type,
                      variant: AppDropdownVariant.compact,
                      searchable: false,
                      items: [
                        for (final t in NaiPreciseRefType.values)
                          AppDropdownItem(
                            value: t,
                            label: _refTypeLabel(context, t),
                          ),
                      ],
                      onChanged: (next) {
                        final updated = liveDraft.copyWith(type: next);
                        _preciseRefs[index] = updated;
                        notifier.value = updated;
                      },
                    ),
                  ),
                  AppMorphVisibility(
                    visible: liveDraft.type.supportsPreferSameOutfit,
                    leadingGap: AppSpacing.xsSm,
                    child: AppTooltip(
                      triggerMode: TooltipTriggerMode.longPress,
                      message: l10n.referencePreferSameOutfit,
                      child: AppToolChip(
                        icon: Icons.checkroom_outlined,
                        label: l10n.referencePreferSameOutfitShort,
                        isSelected: liveDraft.preferSameOutfit,
                        variant: AppToolChipVariant.tinted,
                        fontSize: 11,
                        iconSize: 13,
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.sm,
                          vertical: AppSpacing.xs,
                        ),
                        onTap: () {
                          final updated = liveDraft.copyWith(
                            preferSameOutfit: !liveDraft.preferSameOutfit,
                          );
                          _preciseRefs[index] = updated;
                          notifier.value = updated;
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  AppIconButton(
                    icon: Icons.close_rounded,
                    size: 28,
                    iconSize: 15,
                    variant: AppIconButtonVariant.ghost,
                    tooltip: l10n.delete,
                    onPressed: () =>
                        _mutateState(() => _removePreciseRefAt(index)),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              AppNumberSlider(
                title: l10n.referenceStrength,
                value: liveDraft.strength,
                min: 0.0,
                max: strengthMax,
                step: 0.01,
                fractionDigits: 2,
                allowNegativeInput: true,
                uncapInput: true,
                onChanged: (v) {
                  final updated = liveDraft.copyWith(strength: v);
                  _preciseRefs[index] = updated;
                  notifier.value = updated;
                },
              ),
              AppPanelReveal(
                visible: liveSupportsFidelity,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.micro,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: AppNumberSlider(
                    title: l10n.referenceFidelity,
                    value: liveDraft.fidelity,
                    min: 0.0,
                    max: 1.0,
                    step: 0.01,
                    fractionDigits: 2,
                    allowNegativeInput: true,
                    uncapInput: true,
                    onChanged: (v) {
                      final updated = liveDraft.copyWith(fidelity: v);
                      _preciseRefs[index] = updated;
                      notifier.value = updated;
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildVibeDraftRow(
    BuildContext context,
    int index,
    _DraftVibeRef draft,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final displayPath = draft.displayPath?.trim();
    final hasThumb =
        draft.displayBytes != null ||
        (displayPath != null && displayPath.isNotEmpty);
    final hasRawSource =
        (draft.pendingRawBytes != null && draft.pendingRawBytes!.isNotEmpty) ||
        (draft.savedRawPath != null && draft.savedRawPath!.trim().isNotEmpty);

    return Container(
      padding: const EdgeInsets.all(AppSpacing.smMd),
      decoration: BoxDecoration(
        color: colors.elevatedBackground,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.sm),
                child: Container(
                  width: 40,
                  height: 40,
                  color: colors.mutedBackground,
                  child: hasThumb
                      ? AppBoundedImage(
                          bytes: draft.displayBytes,
                          filePath: draft.displayBytes == null
                              ? displayPath
                              : null,
                          cacheWidth: 96,
                          cacheHeight: 96,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.medium,
                          evictOnDispose: false,
                          errorBuilder: (_, _, _) => Icon(
                            Icons.auto_awesome_motion_outlined,
                            size: 16,
                            color: colors.textMuted,
                          ),
                        )
                      : Icon(
                          Icons.auto_awesome_motion_outlined,
                          size: 16,
                          color: colors.textMuted,
                        ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              AppBadge.pill(
                label: l10n.vibeTabTitle,
                variant: AppBadgeVariant.neutral,
                fontSize: 9.5,
              ),
              const SizedBox(width: AppSpacing.xsSm),
              Expanded(
                child: Text(
                  draft.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
              ),
              if (draft.encodingsByModel.isNotEmpty) ...[
                const SizedBox(width: AppSpacing.xs),
                AppBadge.pill(
                  label: l10n.vibeStatusEncoded,
                  variant: AppBadgeVariant.success,
                  fontSize: 9.5,
                ),
              ],
              const SizedBox(width: AppSpacing.xs),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: () => _mutateState(() => _removeVibeRefAt(index)),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ValueListenableBuilder<_DraftVibeRef>(
            valueListenable: _vibeNotifierFor(draft),
            builder: (context, liveDraft, _) {
              final notifier = _vibeNotifierFor(draft);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AppNumberSlider(
                    title: l10n.referenceStrength,
                    value: liveDraft.strength,
                    min: 0.0,
                    max: 1.0,
                    step: 0.01,
                    fractionDigits: 2,
                    allowNegativeInput: true,
                    uncapInput: true,
                    onChanged: (v) {
                      final updated = liveDraft.copyWith(strength: v);
                      _vibeRefs[index] = updated;
                      notifier.value = updated;
                    },
                  ),
                  if (hasRawSource) ...[
                    const SizedBox(height: AppSpacing.sm),
                    AppNumberSlider(
                      title: l10n.vibeInfoExtracted,
                      value: liveDraft.informationExtracted,
                      min: 0.01,
                      max: 1.0,
                      step: 0.01,
                      fractionDigits: 2,
                      onChanged: (v) {
                        final updated = liveDraft.copyWith(
                          informationExtracted: v,
                        );
                        _vibeRefs[index] = updated;
                        notifier.value = updated;
                      },
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFooterButtons(BuildContext context) {
    final l10n = context.l10n;
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        AppActionButton(
          label: l10n.cancel,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: AppSpacing.sm),
        if (_isSaving) ...[
          const AppMatrixDotLoader(
            variant: AppMatrixDotVariant.pulse,
            dotSize: 2.0,
            gap: 2.0,
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
        AppActionButton(
          label: _isEdit
              ? l10n.libraryEditSaveButton
              : l10n.libraryEditCreateButton,
          icon: Icons.check_rounded,
          height: AppFormMetrics.controlHeight,
          variant: AppActionButtonVariant.primary,
          onPressed: _isSaving ? null : _handleSave,
        ),
      ],
    );
  }

  Widget _buildCategoryChips(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final options = [
      ...PromptComboCategories.defaults,
      _PromptComboEditDialogState._customCategorySentinel,
    ];

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final category in options)
          AppToolChip(
            icon: _categoryIcon(category),
            label:
                category == _PromptComboEditDialogState._customCategorySentinel
                ? l10n.libraryEditCustomCategoryOption
                : comboCategoryLabelOf(l10n, category),
            isSelected: _isCustomCategory
                ? category ==
                      _PromptComboEditDialogState._customCategorySentinel
                : _selectedCategory == category,
            variant: AppToolChipVariant.tinted,
            unselectedBackgroundColor: colors.elevatedBackground,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.smMd,
              vertical: AppSpacing.xsSm,
            ),
            radius: AppRadius.md,
            onTap: () {
              _mutateState(() {
                _isCustomCategory =
                    category ==
                    _PromptComboEditDialogState._customCategorySentinel;
                if (!_isCustomCategory) {
                  _selectedCategory = category;
                }
              });
            },
          ),
      ],
    );
  }

  IconData _categoryIcon(String category) {
    return switch (category) {
      PromptComboCategories.character => Icons.person_outline,
      PromptComboCategories.style => Icons.palette_outlined,
      PromptComboCategories.attire => Icons.checkroom_outlined,
      PromptComboCategories.composition => Icons.crop_free_outlined,
      PromptComboCategories.environment => Icons.landscape_outlined,
      PromptComboCategories.effect => Icons.blur_on_rounded,
      _PromptComboEditDialogState._customCategorySentinel =>
        Icons.edit_outlined,
      _ => Icons.label_outline,
    };
  }
}
