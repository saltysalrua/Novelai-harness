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
              : context.l10n.libraryNewCombo,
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

    final Widget emptyStage = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260, maxHeight: 200),
        child: AppTactileSurface(
          tier: AppTactileTier.card,
          onTap: _pickLocalImage,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          backgroundColor: _isDraggingOver
              ? colors.primaryTint.withValues(alpha: AppOpacity.mutedFill)
              : colors.elevatedBackground,
          semanticButton: true,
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
                  const SizedBox(height: AppSpacing.sm),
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
    );

    Widget buildFittedImage() {
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final screenSize = MediaQuery.sizeOf(context);
      return LayoutBuilder(
        builder: (context, constraints) {
          final logicalWidth =
              constraints.hasBoundedWidth && constraints.maxWidth > 0
              ? constraints.maxWidth
              : screenSize.width;
          final logicalHeight =
              constraints.hasBoundedHeight && constraints.maxHeight > 0
              ? constraints.maxHeight
              : screenSize.height;
          int quantizeDecodePx(double logicalPx) {
            final target = (logicalPx * dpr * 2).ceil();
            return (((target + 127) ~/ 128) * 128).clamp(128, 2048);
          }

          final maxDecodeWidth = quantizeDecodePx(logicalWidth);
          final maxDecodeHeight = quantizeDecodePx(logicalHeight);
          final imgWidget = AppBoundedImage(
            bytes: _previewBytes,
            filePath: _previewBytes == null ? rawPath : null,
            cacheWidth: maxDecodeWidth,
            cacheHeight: maxDecodeHeight,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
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
            transformationController: _previewTransformController,
            minScale: 1,
            maxScale: 5,
            child: Center(child: framed),
          );
        },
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
        child: !hasImage ? emptyStage : buildFittedImage(),
      ),
    );
  }

  Widget _buildPreviewActions(BuildContext context) {
    final l10n = context.l10n;
    final rawPath = _previewImagePath?.trim();
    final hasImage =
        _previewBytes != null || (rawPath != null && rawPath.isNotEmpty);
    const actionPadding = EdgeInsets.symmetric(
      horizontal: AppSpacing.smMd,
      vertical: AppSpacing.xs,
    );

    return Wrap(
      alignment: WrapAlignment.center,
      spacing: AppSpacing.xsSm,
      runSpacing: AppSpacing.xsSm,
      children: [
        AppActionButton(
          icon: Icons.file_upload_outlined,
          label: l10n.libraryEditPickLocalImage,
          variant: AppActionButtonVariant.outlined,
          iconSize: 14,
          height: 30,
          padding: actionPadding,
          onPressed: _pickLocalImage,
        ),
        AppActionButton(
          icon: Icons.image_outlined,
          label: l10n.libraryEditUseCanvasImage,
          variant: AppActionButtonVariant.outlined,
          iconSize: 14,
          height: 30,
          padding: actionPadding,
          onPressed: _useCurrentCanvasImage,
        ),
        if (hasImage)
          AppActionButton(
            icon: Icons.delete_outline,
            label: l10n.libraryEditRemovePreviewImage,
            variant: AppActionButtonVariant.danger,
            iconSize: 14,
            height: 30,
            padding: actionPadding,
            onPressed: _clearPreviewImage,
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
        child: AppTextField(
          controller: _titleController,
          borderless: true,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: colors.textPrimary,
          ),
          hintText: l10n.libraryEditFieldTitleHint,
          hintStyle: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w500,
            color: colors.textMuted.withValues(alpha: 0.75),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        ),
      ),
      const SizedBox(height: AppSpacing.smMd),

      // 2. 分类 (无框一键胶囊)
      _FieldLabel(text: '${l10n.libraryEditFieldCategory} *'),
      const SizedBox(height: AppSpacing.xsSm),
      _buildCategoryChips(context),
      AppPanelReveal(
        visible: _isCustomCategory,
        openDuration: AppMotionDurations.fast,
        closeDuration: AppMotionDurations.quick,
        slideOffset: AppMotionDistances.base,
        enableBlur: false,
        child: Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: AppTextField(
            controller: _customCategoryController,
            hintText: l10n.libraryEditFieldCustomCategoryHint,
          ),
        ),
      ),
      const SizedBox(height: AppSpacing.mdLg),

      // 3. 主提示词 (非风格分类) 或 前置词/后置词 (风格分类) + 4. 负面提示词
      ValueListenableBuilder<TextEditingValue>(
        valueListenable: _customCategoryController,
        builder: (context, _, _) {
          final isStyle = _isStyleCategory;
          final supportsNegative = _supportsNegativePrompt;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppPanelReveal(
                visible: isStyle,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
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
                          _FieldLabel(text: l10n.libraryEditFieldPrefix),
                          AppToolChip(
                            icon: Icons.input_rounded,
                            label: l10n.libraryEditFillAllStyleFromWorkbench,
                            variant: AppToolChipVariant.tinted,
                            fontSize: 11.5,
                            iconSize: 13,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            onTap: _fillStyleFromCurrentWorkspace,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppErrorShake(
                      trigger: _styleShakeTrigger,
                      child: AppTextField(
                        controller: _prefixPromptController,
                        minLines: 3,
                        maxLines: 6,
                        hintText: l10n.libraryEditFieldPrefixHint,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _FieldLabel(text: l10n.libraryEditFieldSuffix),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppTextField(
                      controller: _suffixPromptController,
                      minLines: 2,
                      maxLines: 5,
                      hintText: l10n.libraryEditFieldSuffixHint,
                    ),
                  ],
                ),
              ),
              AppPanelReveal(
                visible: !isStyle,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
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
                          _FieldLabel(text: '${l10n.libraryEditFieldPrompt} *'),
                          AppToolChip(
                            icon: Icons.input_rounded,
                            label: l10n.libraryEditFillFromPrompt,
                            variant: AppToolChipVariant.tinted,
                            fontSize: 11.5,
                            iconSize: 13,
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.sm,
                              vertical: AppSpacing.xs,
                            ),
                            onTap: _fillFromCurrentWorkspacePrompt,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xsSm),
                    AppErrorShake(
                      trigger: _promptShakeTrigger,
                      child: AppTextField(
                        controller: _promptController,
                        minLines: 5,
                        maxLines: 10,
                        hintText: l10n.libraryEditFieldPromptHint,
                      ),
                    ),
                  ],
                ),
              ),

              // 4. 负面提示词 (角色与风格分类时平滑展开)
              AppPanelReveal(
                visible: supportsNegative,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.mdLg),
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
                                _FieldLabel(
                                  text: l10n.metadataNegativePromptTitle,
                                ),
                                const SizedBox(width: AppSpacing.sm),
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
                                horizontal: AppSpacing.sm,
                                vertical: AppSpacing.xs,
                              ),
                              onTap: _fillFromCurrentWorkspaceNegative,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xsSm),
                      AppTextField(
                        controller: _negativePromptController,
                        minLines: 3,
                        maxLines: 6,
                        hintText: l10n.libraryEditFieldNegativeHint,
                      ),
                    ],
                  ),
                ),
              ),

              // 4.2 模型参数与官方预设 (仅风格分类时平滑展开)
              AppPanelReveal(
                visible: isStyle,
                openDuration: AppMotionDurations.fast,
                closeDuration: AppMotionDurations.quick,
                slideOffset: AppMotionDistances.base,
                enableBlur: false,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.mdLg),
                  child: _buildStyleParamsSection(context),
                ),
              ),
            ],
          );
        },
      ),
      const SizedBox(height: AppSpacing.mdLg),

      // 4.5 多角色提示词 (当条目同时包含主提示词与角色提示词时)
      _buildCharactersSection(context),
      const SizedBox(height: AppSpacing.mdLg),

      // 5. 检索标签
      _FieldLabel(text: l10n.libraryEditFieldTags),
      const SizedBox(height: AppSpacing.xsSm),
      AppTextField(
        controller: _tagsController,
        hintText: l10n.libraryEditFieldTagsHint,
      ),
      const SizedBox(height: AppSpacing.lg),

      // 5.2 所属系列 (同一角色多形态或主题合集)
      _buildSeriesSection(context),
      const SizedBox(height: AppSpacing.lg),

      // 5.5 关联条目 (如服装关联所属角色)
      _buildLinkedEntriesSection(context),
      const SizedBox(height: AppSpacing.lg),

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
        duration: AppToastDurations.brief,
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
                  ? l10n.charPromptDeckTabCharacter
                  : '${l10n.charPromptDeckTabCharacter} (${_characterDrafts.length})',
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
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                  onTap: _importCharactersFromWorkspace,
                ),
                AppToolChip(
                  icon: Icons.person_add_alt_1_outlined,
                  label: l10n.charPromptAddCharacter,
                  variant: AppToolChipVariant.tinted,
                  fontSize: 11,
                  iconSize: 12.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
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
          const SizedBox(height: AppSpacing.sm),
          for (var i = 0; i < _characterDrafts.length; i++) ...[
            Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              padding: const EdgeInsets.all(AppSpacing.smMd),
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
                          horizontal: AppSpacing.xsSm,
                          vertical: AppSpacing.xxs,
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
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: AppTextField(
                          controller: _characterDrafts[i].nameController,
                          hintText: l10n.libraryInboxCharacterNameHint,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.xsSm),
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
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _characterDrafts[i].promptController,
                    minLines: 2,
                    maxLines: 4,
                    hintText: l10n.libraryInboxCharacterPromptHint,
                  ),
                  const SizedBox(height: AppSpacing.xsSm),
                  AppTextField(
                    controller: _characterDrafts[i].negativeController,
                    minLines: 1,
                    maxLines: 3,
                    hintText: l10n.libraryInboxCharacterNegativeHint,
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

    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _seriesController,
      builder: (context, _, _) {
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
                  const SizedBox(width: AppSpacing.xsSm),
                  Text(
                    '· ${l10n.librarySeriesCountBadge(siblings.length + 1)}',
                    style: TextStyle(fontSize: 11, color: colors.textMuted),
                  ),
                ],
              ],
            ),
            const SizedBox(height: AppSpacing.xsSm),
            Builder(
              builder: (fieldCtx) => AppTextField(
                controller: _seriesController,
                hintText: l10n.libraryEditSeriesHint,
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
                          const SizedBox(width: AppSpacing.xs),
                        ],
                      ),
                suffixIconConstraints: const BoxConstraints(
                  minWidth: 28,
                  minHeight: 28,
                ),
              ),
            ),
            if (siblings.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.xsSm),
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
      },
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
    final linkableEntries =
        allEntries.where((e) => e.id.isNotEmpty && e.id != currentId).toList()
          ..sort((a, b) {
            if (a.isCharacter != b.isCharacter) return a.isCharacter ? -1 : 1;
            return a.title.compareTo(b.title);
          });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FieldLabel(
          text: selectedEntries.isEmpty
              ? l10n.chatLibraryMentionLinkedEntries
              : '${l10n.chatLibraryMentionLinkedEntries} (${selectedEntries.length})',
        ),
        const SizedBox(height: AppSpacing.xsSm),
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
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.sm,
                    AppSpacing.xs,
                    5,
                    AppSpacing.xs,
                  ),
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
                      const SizedBox(width: AppSpacing.xs),
                      Text(
                        comboCategoryLabelOf(l10n, entry.category),
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.textMuted,
                        ),
                      ),
                      const SizedBox(width: 5),
                      AppMinHitTarget(
                        child: AppTactileSurface(
                          tier: AppTactileTier.micro,
                          onTap: () => _mutateState(
                            () => _linkedEntryIds.remove(entry.id),
                          ),
                          borderRadius: BorderRadius.circular(AppRadius.pill),
                          semanticButton: true,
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
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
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
}
