part of '../prompt_combo_edit_dialog.dart';

/// 词组合编辑弹窗各区块表单与参考图列表构建分部
extension _PromptComboEditorSections on _PromptComboEditDialogState {
  Widget _buildDialogTopRow(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Text(
          _isEdit
              ? context.l10n.libraryEditDialogTitleEdit
              : context.l10n.libraryEditDialogTitleNew,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colors.textMuted,
          ),
        ),
        const Spacer(),
        AppIconButton(
          icon: Icons.close_rounded,
          size: 28,
          iconSize: 18,
          variant: AppIconButtonVariant.ghost,
          tooltip: context.l10n.close,
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
        ),
      ],
    );
  }

  Widget _buildPreviewStage(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final rawPath = _previewImagePath?.trim();
    final hasImage =
        _previewBytes != null || (rawPath != null && rawPath.isNotEmpty);

    final ImageProvider<Object>? image = _previewBytes != null
        ? MemoryImage(_previewBytes!)
        : (rawPath != null && rawPath.isNotEmpty)
        ? FileImage(File(rawPath))
        : null;

    Widget emptyStage = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 200),
        child: Material(
          color: _isDraggingOver
              ? colors.primaryTint.withValues(alpha: 0.65)
              : colors.elevatedBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          child: InkWell(
            onTap: _pickLocalImage,
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_photo_alternate_outlined,
                      size: 32,
                      color: colors.textMuted.withValues(alpha: 0.7),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      l10n.libraryEditPosterTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Widget buildFittedImage() {
      final imgWidget = Image(
        image: image!,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => emptyStage,
      );
      final ratio = _previewAspectRatio;
      final framed = ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        child: ratio != null
            ? AspectRatio(aspectRatio: ratio, child: imgWidget)
            : imgWidget,
      );
      return InteractiveViewer(
        key: ValueKey(image),
        minScale: 1,
        maxScale: 5,
        child: Center(child: framed),
      );
    }

    final canAcceptDrop =
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        TickerMode.valuesOf(context).enabled;
    return DropTarget(
      enable: canAcceptDrop,
      onDragEntered: (_) {
        if (!canAcceptDrop) return;
        _mutateState(() => _isDraggingOver = true);
      },
      onDragExited: (_) => _mutateState(() => _isDraggingOver = false),
      onDragDone: (details) async {
        _mutateState(() => _isDraggingOver = false);
        if (!canAcceptDrop) return;
        await _handleDroppedFiles(details);
      },
      child: AnimatedContainer(
        duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
        curve: AppMotionCurves.smoothOut,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: _isDraggingOver
              ? Border.all(color: colors.primary, width: 1.5)
              : null,
        ),
        child: !hasImage || image == null ? emptyStage : buildFittedImage(),
      ),
    );
  }

  Widget _buildPreviewActions(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final rawPath = _previewImagePath?.trim();
    final hasImage =
        _previewBytes != null || (rawPath != null && rawPath.isNotEmpty);

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 6,
      runSpacing: 6,
      children: [
        AppToolChip(
          icon: Icons.file_upload_outlined,
          label: l10n.libraryEditPickLocalImage,
          variant: AppToolChipVariant.tinted,
          unselectedBackgroundColor: colors.elevatedBackground,
          onTap: _pickLocalImage,
        ),
        AppToolChip(
          icon: Icons.image_outlined,
          label: l10n.libraryEditUseCanvasImage,
          variant: AppToolChipVariant.tinted,
          unselectedBackgroundColor: colors.elevatedBackground,
          onTap: _useCurrentCanvasImage,
        ),
        if (hasImage)
          AppToolChip(
            icon: Icons.delete_outline,
            label: l10n.libraryEditRemovePreviewImage,
            variant: AppToolChipVariant.tinted,
            unselectedBackgroundColor: colors.errorSurface,
            onTap: _clearPreviewImage,
          ),
      ],
    );
  }

  List<Widget> _buildFormFields(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;

    return [
      // 1. 标题 (Notion 页面大标题风格，无外框)
      _FieldLabel(text: '${l10n.libraryEditFieldTitle} *'),
      AppErrorShake(
        trigger: _titleShakeTrigger,
        child: TextField(
          controller: _titleController,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
          decoration: InputDecoration(
            hintText: l10n.libraryEditFieldTitleHint,
            hintStyle: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w500,
              color: colors.textMuted.withValues(alpha: 0.75),
            ),
            filled: false,
            hoverColor: Colors.transparent,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 4),
          ),
        ),
      ),
      const SizedBox(height: 10),

      // 2. 分类 (无框一键胶囊)
      _FieldLabel(text: '${l10n.libraryEditFieldCategory} *'),
      const SizedBox(height: 6),
      _buildCategoryChips(context),
      AppPanelReveal(
        visible: _isCustomCategory,
        openDuration: AppMotionDurations.fast,
        closeDuration: AppMotionDurations.quick,
        slideOffset: AppMotionDistances.base,
        enableBlur: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: TextField(
            controller: _customCategoryController,
            style: TextStyle(fontSize: 13, color: colors.textPrimary),
            decoration: _softFieldDecoration(
              context,
              hintText: l10n.libraryEditFieldCustomCategoryHint,
            ),
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 3. 主提示词 (非风格分类) 或 前置词/后置词 (风格分类)
      if (_isStyleCategory) ...[
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              _FieldLabel(text: l10n.libraryEditFieldPrefix),
              AppToolChip(
                icon: Icons.input_rounded,
                label: l10n.libraryEditFillAllStyleFromWorkbench,
                variant: AppToolChipVariant.tinted,
                fontSize: 11.5,
                iconSize: 13,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                onTap: _fillStyleFromCurrentWorkspace,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        AppErrorShake(
          trigger: _styleShakeTrigger,
          child: TextField(
            controller: _prefixPromptController,
            minLines: 3,
            maxLines: 6,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: colors.textPrimary,
            ),
            decoration: _softFieldDecoration(
              context,
              hintText: l10n.libraryEditFieldPrefixHint,
              contentPadding: const EdgeInsets.all(12),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _FieldLabel(text: l10n.libraryEditFieldSuffix),
        const SizedBox(height: 6),
        TextField(
          controller: _suffixPromptController,
          minLines: 2,
          maxLines: 5,
          style: TextStyle(
            fontSize: 13,
            height: 1.5,
            color: colors.textPrimary,
          ),
          decoration: _softFieldDecoration(
            context,
            hintText: l10n.libraryEditFieldSuffixHint,
            contentPadding: const EdgeInsets.all(12),
          ),
        ),
      ] else ...[
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              _FieldLabel(text: '${l10n.libraryEditFieldPrompt} *'),
              AppToolChip(
                icon: Icons.input_rounded,
                label: l10n.libraryEditFillFromPrompt,
                variant: AppToolChipVariant.tinted,
                fontSize: 11.5,
                iconSize: 13,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                onTap: _fillFromCurrentWorkspacePrompt,
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        AppErrorShake(
          trigger: _promptShakeTrigger,
          child: TextField(
            controller: _promptController,
            minLines: 5,
            maxLines: 10,
            style: TextStyle(
              fontSize: 13,
              height: 1.5,
              color: colors.textPrimary,
            ),
            decoration: _softFieldDecoration(
              context,
              hintText: l10n.libraryEditFieldPromptHint,
              contentPadding: const EdgeInsets.all(12),
            ),
          ),
        ),
      ],

      // 4. 负面提示词 (角色与风格分类时平滑展开)
      AppPanelReveal(
        visible: _supportsNegativePrompt,
        openDuration: AppMotionDurations.fast,
        closeDuration: AppMotionDurations.quick,
        slideOffset: AppMotionDistances.base,
        enableBlur: false,
        child: Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _FieldLabel(text: l10n.libraryEditFieldNegative),
                        const SizedBox(width: 8),
                        Text(
                          l10n.libraryEditCharacterOnlyBadge,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: colors.error,
                          ),
                        ),
                      ],
                    ),
                    AppToolChip(
                      icon: Icons.input_rounded,
                      label: l10n.libraryEditFillFromNegative,
                      variant: AppToolChipVariant.tinted,
                      fontSize: 11.5,
                      iconSize: 13,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      onTap: _fillFromCurrentWorkspaceNegative,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _negativePromptController,
                minLines: 3,
                maxLines: 6,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.5,
                  color: colors.textPrimary,
                ),
                decoration: _softFieldDecoration(
                  context,
                  hintText: l10n.libraryEditFieldNegativeHint,
                  contentPadding: const EdgeInsets.all(12),
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // 4.5 多角色提示词 (当条目同时包含主提示词与角色提示词时)
      _buildCharactersSection(context),
      const SizedBox(height: 14),

      // 5. 检索标签
      _FieldLabel(text: l10n.libraryEditFieldTags),
      const SizedBox(height: 6),
      TextField(
        controller: _tagsController,
        style: TextStyle(fontSize: 13, color: colors.textPrimary),
        decoration: _softFieldDecoration(
          context,
          hintText: l10n.libraryEditFieldTagsHint,
        ),
      ),
      const SizedBox(height: 16),

      // 5.2 所属系列 (同一角色多形态或主题合集)
      _buildSeriesSection(context),
      const SizedBox(height: 16),

      // 5.5 关联条目 (如服装关联所属角色)
      _buildLinkedEntriesSection(context),
      const SizedBox(height: 16),

      // 6. 关联精准参考图与 Vibe Transfer
      _buildReferenceGuidesSection(context),
    ];
  }

  void _importCharactersFromWorkspace() {
    final enabled = widget.viewModel.params.enabledCharacterPrompts;
    if (enabled.isEmpty) {
      showAppToast(
        context,
        message: context.l10n.libraryEditWorkspaceCharsEmpty,
        tone: AppToastTone.info,
        duration: const Duration(milliseconds: 1400),
      );
      return;
    }
    _mutateState(() {
      for (final c in enabled) {
        _characterDrafts.add(
          _DraftComboCharacter(
            name: c.name,
            prompt: c.prompt,
            negativePrompt: c.negativePrompt,
          ),
        );
      }
    });
  }

  Widget _buildCharactersSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            _FieldLabel(
              text: _characterDrafts.isEmpty
                  ? l10n.libraryEditFieldCharacters
                  : '${l10n.libraryEditFieldCharacters} (${_characterDrafts.length})',
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                AppToolChip(
                  icon: Icons.input_rounded,
                  label: l10n.libraryEditImportWorkspaceChars,
                  variant: AppToolChipVariant.tinted,
                  fontSize: 11,
                  iconSize: 12.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  onTap: _importCharactersFromWorkspace,
                ),
                AppToolChip(
                  icon: Icons.person_add_alt_1_outlined,
                  label: l10n.libraryInboxAddCharacter,
                  variant: AppToolChipVariant.tinted,
                  fontSize: 11,
                  iconSize: 12.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  onTap: () => _mutateState(
                    () => _characterDrafts.add(_DraftComboCharacter()),
                  ),
                ),
              ],
            ),
          ],
        ),
        if (_characterDrafts.isNotEmpty) ...[
          const SizedBox(height: 8),
          for (var i = 0; i < _characterDrafts.length; i++) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.elevatedBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colors.errorSurface,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          '#${i + 1}',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: colors.error,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _characterDrafts[i].nameController,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: colors.textPrimary,
                          ),
                          decoration: _softFieldDecoration(
                            context,
                            hintText: l10n.libraryInboxCharacterNameHint,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      AppIconButton(
                        icon: Icons.delete_outline,
                        size: 26,
                        iconSize: 14.5,
                        iconColor: colors.error,
                        variant: AppIconButtonVariant.ghost,
                        tooltip: l10n.delete,
                        onPressed: () {
                          _mutateState(() {
                            final removed = _characterDrafts.removeAt(i);
                            removed.dispose();
                          });
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _characterDrafts[i].promptController,
                    minLines: 2,
                    maxLines: 4,
                    style: TextStyle(
                      fontSize: 12.5,
                      height: 1.45,
                      color: colors.textPrimary,
                    ),
                    decoration: _softFieldDecoration(
                      context,
                      hintText: l10n.libraryInboxCharacterPromptHint,
                      contentPadding: const EdgeInsets.all(10),
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: _characterDrafts[i].negativeController,
                    minLines: 1,
                    maxLines: 3,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.4,
                      color: colors.textPrimary,
                    ),
                    decoration: _softFieldDecoration(
                      context,
                      hintText: l10n.libraryInboxCharacterNegativeHint,
                      contentPadding: const EdgeInsets.all(10),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildSeriesSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final currentId = widget.initialEntry?.id;
    final allEntries = widget.viewModel.library.entries;
    final existingSeriesGroups = groupEntriesBySeries(allEntries);
    final currentSeries = _seriesController.text.trim();
    final currentSeriesLower = currentSeries.toLowerCase();
    final siblings = currentSeries.isEmpty
        ? const <PromptComboEntry>[]
        : allEntries
              .where(
                (e) =>
                    e.id != currentId &&
                    e.series.trim().toLowerCase() == currentSeriesLower,
              )
              .toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _FieldLabel(text: l10n.libraryEditFieldSeries),
            if (siblings.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                '· ${l10n.librarySeriesCountBadge(siblings.length + 1)}',
                style: TextStyle(fontSize: 11, color: colors.textMuted),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Builder(
          builder: (fieldCtx) => TextField(
            controller: _seriesController,
            style: TextStyle(fontSize: 13, color: colors.textPrimary),
            decoration: _softFieldDecoration(
              context,
              hintText: l10n.libraryEditSeriesHint,
            ).copyWith(
              suffixIcon:
                  currentSeries.isEmpty && existingSeriesGroups.isEmpty
                  ? null
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (currentSeries.isNotEmpty)
                          AppIconButton(
                            icon: Icons.close_rounded,
                            size: 28,
                            iconSize: 14.5,
                            variant: AppIconButtonVariant.ghost,
                            iconColor: colors.textMuted,
                            tooltip: l10n.clear,
                            onPressed: () => _seriesController.clear(),
                          ),
                        if (existingSeriesGroups.isNotEmpty)
                          AppIconButton(
                            icon: Icons.keyboard_arrow_down_rounded,
                            size: 28,
                            iconSize: 17,
                            variant: AppIconButtonVariant.ghost,
                            iconColor: colors.textSecondary,
                            tooltip: l10n.librarySeriesLabel,
                            onPressed: () => _openSeriesPickerPopover(
                              fieldCtx,
                              existingSeriesGroups,
                            ),
                          ),
                        const SizedBox(width: 4),
                      ],
                    ),
              suffixIconConstraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 28,
              ),
            ),
          ),
        ),
        if (siblings.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${l10n.libraryEditSeriesSiblings}：'
            '${siblings.take(6).map((s) => s.title).join(' · ')}'
            '${siblings.length > 6 ? ' 等 ${siblings.length} 项' : ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: colors.textMuted,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _openSeriesPickerPopover(
    BuildContext anchorContext,
    List<PromptLibrarySeriesGroup> groups,
  ) async {
    final box = anchorContext.findRenderObject() as RenderBox?;
    final fieldWidth = (box != null && box.hasSize) ? box.size.width : 320.0;
    final selected = await showAnchoredPopover<String>(
      context: anchorContext,
      preferAbove: true,
      gap: 4,
      minWidth: fieldWidth.clamp(220.0, 380.0),
      maxWidth: fieldWidth.clamp(240.0, 420.0),
      maxHeight: 280,
      builder: (_) => _SeriesPickerPopoverSheet(
        groups: groups,
        currentSeries: _seriesController.text.trim(),
      ),
    );
    if (!mounted || selected == null) return;
    _seriesController.text = selected;
  }

  Widget _buildLinkedEntriesSection(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final currentId = widget.initialEntry?.id;
    final allEntries = widget.viewModel.library.entries;
    final byId = <String, PromptComboEntry>{
      for (final e in allEntries)
        if (e.id.isNotEmpty) e.id: e,
    };
    final selectedEntries = _linkedEntryIds
        .map((id) => byId[id])
        .whereType<PromptComboEntry>()
        .toList(growable: false);
    final linkableEntries = allEntries
        .where((e) => e.id.isNotEmpty && e.id != currentId)
        .toList()
      ..sort((a, b) {
        if (a.isCharacter != b.isCharacter) return a.isCharacter ? -1 : 1;
        return a.title.compareTo(b.title);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(
          text: selectedEntries.isEmpty
              ? l10n.libraryEditFieldLinkedEntries
              : '${l10n.libraryEditFieldLinkedEntries} (${selectedEntries.length})',
        ),
        const SizedBox(height: 6),
        if (linkableEntries.isEmpty && selectedEntries.isEmpty)
          Text(
            l10n.libraryEditLinkedEntryEmpty,
            style: TextStyle(fontSize: 11.5, color: colors.textMuted),
          )
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final entry in selectedEntries)
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 4, 5, 4),
                  decoration: BoxDecoration(
                    color: colors.elevatedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: entry.isCharacter
                              ? colors.error
                              : colors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(
                        entry.title,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        comboCategoryLabelOf(l10n, entry.category),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 5),
                      MouseRegion(
                        cursor: SystemMouseCursors.click,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _mutateState(
                            () => _linkedEntryIds.remove(entry.id),
                          ),
                          child: Icon(
                            Icons.close_rounded,
                            size: 13.5,
                            color: colors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (linkableEntries.isNotEmpty)
                Builder(
                  builder: (btnCtx) => AppToolChip(
                    icon: Icons.add_link_rounded,
                    label: l10n.libraryEditAddLinkedEntry,
                    variant: AppToolChipVariant.tinted,
                    unselectedBackgroundColor: colors.elevatedBackground,
                    fontSize: 11.5,
                    iconSize: 13.5,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    onTap: () => _openLinkedEntriesPickerPopover(
                      btnCtx,
                      linkableEntries,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _openLinkedEntriesPickerPopover(
    BuildContext anchorContext,
    List<PromptComboEntry> candidates,
  ) async {
    await showAnchoredPopover<void>(
      context: anchorContext,
      preferAbove: true,
      gap: 6,
      minWidth: 320,
      maxWidth: 360,
      maxHeight: 360,
      builder: (_) => _LinkedEntriesMultiPickerSheet(
        candidates: candidates,
        selectedIds: _linkedEntryIds,
        onToggle: (id) {
          _mutateState(() {
            if (_linkedEntryIds.contains(id)) {
              _linkedEntryIds.remove(id);
            } else {
              _linkedEntryIds.add(id);
            }
          });
        },
      ),
    );
  }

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
        final parsed = await VibeTransferService.parseImportedFile(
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
                onPressed: () => _mutateState(() => _preciseRefs.removeAt(index)),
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
    final options = [...PromptComboCategories.defaults, _PromptComboEditDialogState._customCategorySentinel];

    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final category in options)
          AppToolChip(
            icon: _categoryIcon(category),
            label: category == _PromptComboEditDialogState._customCategorySentinel
                ? l10n.libraryEditCustomCategoryOption
                : comboCategoryLabelOf(l10n, category),
            isSelected: _isCustomCategory
                ? category == _PromptComboEditDialogState._customCategorySentinel
                : _selectedCategory == category,
            variant: AppToolChipVariant.tinted,
            unselectedBackgroundColor: colors.elevatedBackground,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            radius: AppRadius.md,
            onTap: () {
              _mutateState(() {
                _isCustomCategory = category == _PromptComboEditDialogState._customCategorySentinel;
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
      _PromptComboEditDialogState._customCategorySentinel => Icons.edit_outlined,
      _ => Icons.label_outline,
    };
  }
}
