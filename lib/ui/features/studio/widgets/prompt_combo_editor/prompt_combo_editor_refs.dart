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
        duration: const Duration(milliseconds: 1400),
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
      duration: const Duration(milliseconds: 1400),
    );
  }

  Future<void> _pickPreciseRefFiles() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        allowMultiple: true,
        withData: true,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final added = <_DraftPreciseRef>[];
      for (final file in result.files) {
        Uint8List? bytes = file.bytes;
        if ((bytes == null || bytes.isEmpty) &&
            file.path != null &&
            file.path!.isNotEmpty) {
          final f = File(file.path!);
          if (await f.exists()) bytes = await f.readAsBytes();
        }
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
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: [
          'png',
          'jpg',
          'jpeg',
          'webp',
          'naiv4vibe',
          'naiv4vibebundle',
        ],
        allowMultiple: true,
        withData: true,
      );
      if (!mounted || result == null || result.files.isEmpty) return;
      final added = <_DraftVibeRef>[];
      for (final file in result.files) {
        Uint8List? bytes = file.bytes;
        if ((bytes == null || bytes.isEmpty) &&
            file.path != null &&
            file.path!.isNotEmpty) {
          final f = File(file.path!);
          if (await f.exists()) bytes = await f.readAsBytes();
        }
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

  String _refTypeLabel(BuildContext context, NaiPreciseRefType type) {
    final l10n = context.l10n;
    return switch (type) {
      NaiPreciseRefType.character => l10n.referenceTypeCharacter,
      NaiPreciseRefType.characterAndStyle =>
        l10n.referenceTypeCharacterAndStyle,
      NaiPreciseRefType.style => l10n.referenceTypeStyle,
      NaiPreciseRefType.outfit => l10n.referenceTypeOutfit,
    };
  }

  Widget _buildReferenceGuidesSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FieldLabel(text: l10n.libraryEditFieldReferenceGuides),
            if (_preciseRefs.isNotEmpty || _vibeRefs.isNotEmpty) ...[
              const SizedBox(width: 6),
              AppBadge.pill(
                label: '${_preciseRefs.length + _vibeRefs.length}',
                variant: AppBadgeVariant.neutral,
                fontSize: 10,
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            AppToolChip(
              icon: Icons.input_rounded,
              label: l10n.libraryEditImportWorkspaceRefs,
              variant: AppToolChipVariant.tinted,
              fontSize: 11.5,
              iconSize: 13,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onTap: _importRefsFromCurrentWorkspace,
            ),
            AppToolChip(
              icon: Icons.style_outlined,
              label: l10n.libraryEditAddPreciseRef,
              variant: AppToolChipVariant.tinted,
              unselectedBackgroundColor: colors.elevatedBackground,
              fontSize: 11.5,
              iconSize: 13,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onTap: _pickPreciseRefFiles,
            ),
            AppToolChip(
              icon: Icons.auto_awesome_motion_outlined,
              label: l10n.libraryEditAddVibeRef,
              variant: AppToolChipVariant.tinted,
              unselectedBackgroundColor: colors.elevatedBackground,
              fontSize: 11.5,
              iconSize: 13,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onTap: _pickVibeRefFiles,
            ),
          ],
        ),
        if (_preciseRefs.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var i = 0; i < _preciseRefs.length; i++) ...[
            _buildPreciseDraftRow(context, i, _preciseRefs[i]),
            const SizedBox(height: 6),
          ],
        ],
        if (_vibeRefs.isNotEmpty) ...[
          const SizedBox(height: 4),
          for (var i = 0; i < _vibeRefs.length; i++) ...[
            _buildVibeDraftRow(context, i, _vibeRefs[i]),
            const SizedBox(height: 6),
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
    final ImageProvider? thumb = draft.pendingBytes != null
        ? MemoryImage(draft.pendingBytes!)
        : (savedPath != null && savedPath.isNotEmpty
              ? FileImage(File(savedPath))
              : null);

    return Container(
      padding: const EdgeInsets.all(10),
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
                  child: thumb != null
                      ? Image(
                          image: ResizeImage(
                            thumb,
                            width: 96,
                            height: 96,
                            policy: ResizeImagePolicy.fit,
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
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
              const SizedBox(width: 8),
              AppBadge.pill(
                label: l10n.tabReference,
                variant: AppBadgeVariant.primary,
                fontSize: 9.5,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: AppDropdown<NaiPreciseRefType>(
                  value: draft.type,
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
                    _mutateState(() {
                      _preciseRefs[index] = draft.copyWith(type: next);
                    });
                  },
                ),
              ),
              if (draft.type.supportsPreferSameOutfit) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: l10n.referencePreferSameOutfit,
                  child: AppToolChip(
                    icon: Icons.checkroom_outlined,
                    label: l10n.referencePreferSameOutfitShort,
                    isSelected: draft.preferSameOutfit,
                    variant: AppToolChipVariant.tinted,
                    fontSize: 11,
                    iconSize: 13,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onTap: () {
                      _mutateState(() {
                        _preciseRefs[index] = draft.copyWith(
                          preferSameOutfit: !draft.preferSameOutfit,
                        );
                      });
                    },
                  ),
                ),
              ],
              const SizedBox(width: 4),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: () =>
                    _mutateState(() => _preciseRefs.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AppNumberSlider(
            title: l10n.referenceStrength,
            value: draft.strength,
            min: 0.0,
            max: strengthMax,
            step: 0.01,
            fractionDigits: 2,
            allowNegativeInput: true,
            uncapInput: true,
            onChanged: (v) {
              _mutateState(() {
                _preciseRefs[index] = draft.copyWith(strength: v);
              });
            },
          ),
          if (supportsFidelity) ...[
            const SizedBox(height: 8),
            AppNumberSlider(
              title: l10n.referenceFidelity,
              value: draft.fidelity,
              min: 0.0,
              max: 1.0,
              step: 0.01,
              fractionDigits: 2,
              allowNegativeInput: true,
              uncapInput: true,
              onChanged: (v) {
                _mutateState(() {
                  _preciseRefs[index] = draft.copyWith(fidelity: v);
                });
              },
            ),
          ],
        ],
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
    final ImageProvider? thumb = draft.displayBytes != null
        ? MemoryImage(draft.displayBytes!)
        : (displayPath != null && displayPath.isNotEmpty
              ? FileImage(File(displayPath))
              : null);
    final hasRawSource =
        (draft.pendingRawBytes != null && draft.pendingRawBytes!.isNotEmpty) ||
        (draft.savedRawPath != null && draft.savedRawPath!.trim().isNotEmpty);

    return Container(
      padding: const EdgeInsets.all(10),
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
                  child: thumb != null
                      ? Image(
                          image: ResizeImage(
                            thumb,
                            width: 96,
                            height: 96,
                            policy: ResizeImagePolicy.fit,
                          ),
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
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
              const SizedBox(width: 8),
              AppBadge.pill(
                label: l10n.vibeTabTitle,
                variant: AppBadgeVariant.neutral,
                fontSize: 9.5,
              ),
              const SizedBox(width: 6),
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
                const SizedBox(width: 4),
                AppBadge.pill(
                  label: l10n.vibeStatusEncoded,
                  variant: AppBadgeVariant.success,
                  fontSize: 9.5,
                ),
              ],
              const SizedBox(width: 4),
              AppIconButton(
                icon: Icons.close_rounded,
                size: 28,
                iconSize: 15,
                variant: AppIconButtonVariant.ghost,
                tooltip: l10n.delete,
                onPressed: () => _mutateState(() => _vibeRefs.removeAt(index)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AppNumberSlider(
            title: l10n.referenceStrength,
            value: draft.strength,
            min: 0.0,
            max: 1.0,
            step: 0.01,
            fractionDigits: 2,
            allowNegativeInput: true,
            uncapInput: true,
            onChanged: (v) {
              _mutateState(() {
                _vibeRefs[index] = draft.copyWith(strength: v);
              });
            },
          ),
          if (hasRawSource) ...[
            const SizedBox(height: 8),
            AppNumberSlider(
              title: l10n.vibeInfoExtracted,
              value: draft.informationExtracted,
              min: 0.01,
              max: 1.0,
              step: 0.01,
              fractionDigits: 2,
              onChanged: (v) {
                _mutateState(() {
                  _vibeRefs[index] = draft.copyWith(informationExtracted: v);
                });
              },
            ),
          ],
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
          variant: AppActionButtonVariant.ghost,
          onPressed: () => Navigator.of(context).pop(),
        ),
        const SizedBox(width: 8),
        if (_isSaving) ...[
          const AppMatrixDotLoader(
            variant: AppMatrixDotVariant.pulse,
            dotSize: 2.0,
            gap: 2.0,
          ),
          const SizedBox(width: 8),
        ],
        AppActionButton(
          label: _isEdit
              ? l10n.libraryEditSaveButton
              : l10n.libraryEditCreateButton,
          icon: Icons.check_rounded,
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
      PromptComboCategories.effect => Icons.auto_awesome_outlined,
      _PromptComboEditDialogState._customCategorySentinel =>
        Icons.edit_outlined,
      _ => Icons.label_outline,
    };
  }
}
