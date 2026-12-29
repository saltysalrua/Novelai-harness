part of 'resolution_pad_picker.dart';

/// 极简无套娃比例像素面板 + 收藏与近期分辨率分区管理视图
extension _ResolutionPadRatioSectionExt on _ResolutionPadPickerState {
  static const List<AspectRatioPreset> _ratioRow1 = [
    (label: '1:1', w: 1, h: 1),
    (label: '2:3', w: 2, h: 3),
    (label: '3:4', w: 3, h: 4),
    (label: '9:16', w: 9, h: 16),
  ];

  static const List<AspectRatioPreset> _ratioRow2 = [
    (label: '3:2', w: 3, h: 2),
    (label: '4:3', w: 4, h: 3),
    (label: '16:9', w: 16, h: 9),
    (label: '21:9', w: 21, h: 9),
  ];

  void _handleToggleCurrentFavorite(BuildContext context) {
    final wasFav = _isCurrentFavorite;
    final w = widget.width;
    final h = widget.height;
    final sizeText = '$w×$h';
    widget.onToggleFavorite?.call();

    final l10n = context.l10n;
    if (wasFav) {
      showAppToast(
        context,
        message: l10n.resolutionUnfavoritedToast(sizeText),
        icon: Icons.star_outline_rounded,
        usePrimaryAccent: true,
        duration: AppToastDurations.brief,
        dedupeKey: 'resolution_fav_toggle',
      );
    } else {
      final entry = ResolutionEntry(width: w, height: h, isFavorite: true);
      showAppToast(
        context,
        message: l10n.resolutionFavoritedToast(sizeText),
        icon: Icons.star_rounded,
        usePrimaryAccent: true,
        duration: AppToastDurations.standard,
        dedupeKey: 'resolution_fav_toggle',
        actionLabel: widget.onRenameFavoriteEntry != null
            ? l10n.resolutionSetLabelAction
            : null,
        onAction: widget.onRenameFavoriteEntry != null
            ? () {
                if (mounted) {
                  unawaited(_openRenameDialog(this.context, entry));
                }
              }
            : null,
      );
    }
  }

  Widget _buildRatioMpPanel(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ValueListenableBuilder<({int width, int height, bool isDragging})>(
      valueListenable: _previewNotifier,
      builder: (context, preview, _) {
        final matchedPreset = ResolutionMath.matchUiAspectPreset(
          preview.width,
          preview.height,
        );
        final currentMp = ((preview.width * preview.height) / 1000000.0).clamp(
          0.25,
          4.0,
        );
        final sliderMax = _lockOpusFree ? 1.05 : 4.0;
        final sliderValue = currentMp.clamp(0.25, sliderMax);
        final activeMpPreset = _matchClosestMpPreset(currentMp);

        return AppSoftContainer(
          key: const ValueKey('resolution_ratio_mp_panel'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. 比例小标题行 + 右侧双格纯数字 W : H 比例输入
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    l10n.resolutionCustomRatioHint,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  _CustomRatioInputField(
                    widthController: _ratioWController,
                    heightController: _ratioHController,
                    widthFocusNode: _ratioWFocusNode,
                    heightFocusNode: _ratioHFocusNode,
                    onSubmitted: _submitSplitAspectRatio,
                    onReset: () =>
                        _syncRatioControllers(widget.width, widget.height),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),

              // 2. 规整 2 × 4 等宽比例网格（严格对齐，零硬边）
              _buildAspectGridRow(_ratioRow1, matchedPreset?.label),
              const SizedBox(height: 5),
              _buildAspectGridRow(_ratioRow2, matchedPreset?.label),
              const SizedBox(height: AppSpacing.md),

              // 3. 总像素量小标题行 + 右侧紧凑「Opus 免费」锁胶囊
              Row(
                children: [
                  Text(
                    '${l10n.resolutionTotalPixelsLabel} (MP)',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: colors.textSecondary,
                    ),
                  ),
                  const Spacer(),
                  AppTactileSurface(
                    key: const ValueKey('resolution_lock_opus_free_switch'),
                    tier: AppTactileTier.button,
                    onTap: () => _toggleOpusFreeLock(!_lockOpusFree),
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    focusBorderRadius: BorderRadius.circular(AppRadius.pill),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: 3,
                    ),
                    backgroundColor: _lockOpusFree
                        ? colors.success.withValues(alpha: 0.14)
                        : colors.mutedBackground,
                    hoverColor: _lockOpusFree
                        ? colors.success.withValues(alpha: 0.2)
                        : colors.borderSubtle,
                    semanticButton: true,
                    semanticSelected: _lockOpusFree,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _lockOpusFree
                              ? Icons.lock_rounded
                              : Icons.lock_open_rounded,
                          size: 11.5,
                          color: _lockOpusFree
                              ? colors.success
                              : colors.textMuted,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          l10n.opusFree,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: _lockOpusFree
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: _lockOpusFree
                                ? colors.success
                                : colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsSm),

              // 4. 5 等分满宽快捷像素档位
              Row(
                children: [
                  for (
                    var i = 0;
                    i < ResolutionMath.quickMegapixelPresets.length;
                    i++
                  ) ...[
                    if (i > 0) const SizedBox(width: 5),
                    Expanded(
                      child: _buildMpPresetCell(
                        mp: ResolutionMath.quickMegapixelPresets[i],
                        selected:
                            activeMpPreset ==
                            ResolutionMath.quickMegapixelPresets[i],
                        dimmedByLock:
                            _lockOpusFree &&
                            ResolutionMath.quickMegapixelPresets[i] *
                                    1000000.0 >
                                ResolutionMath.opusFreeMaxPixels,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: AppSpacing.sm),

              // 5. 紧凑无重复标题连续微调滑块
              AppNumberSlider(
                value: sliderValue,
                min: 0.25,
                max: sliderMax,
                fractionDigits: 2,
                step: 0.05,
                onPreviewChanged: _previewMegapixels,
                onChanged: _commitMegapixels,
              ),
            ],
          ),
        );
      },
    );
  }

  double? _matchClosestMpPreset(double currentMp) {
    double? best;
    var bestDiff = double.infinity;
    for (final preset in ResolutionMath.quickMegapixelPresets) {
      final diff = (currentMp - preset).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        best = preset;
      }
    }
    return best != null && bestDiff <= 0.08 ? best : null;
  }

  Widget _buildAspectGridRow(
    List<AspectRatioPreset> row,
    String? matchedLabel,
  ) {
    return Row(
      children: [
        for (var i = 0; i < row.length; i++) ...[
          if (i > 0) const SizedBox(width: 5),
          Expanded(
            child: _ResolutionGridCell(
              key: ValueKey('resolution_ratio_pill_${row[i].label}'),
              label: row[i].label,
              selected: matchedLabel == row[i].label,
              onTap: () => _applyAspectRatio(row[i].w / row[i].h),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildMpPresetCell({
    required double mp,
    required bool selected,
    required bool dimmedByLock,
  }) {
    return _ResolutionGridCell(
      key: ValueKey('resolution_mp_pill_$mp'),
      label: '${mp.toStringAsFixed(1)}M',
      selected: selected,
      dimmed: dimmedByLock,
      onTap: dimmedByLock ? null : () => _applyMegapixels(mp),
    );
  }

  Widget _buildSavedResolutionsStrip(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final favorites = widget.favoriteResolutions;
    final favKeys = {for (final f in favorites) f.key};
    final recents = widget.recentResolutions
        .where((r) => !favKeys.contains(r.key))
        .toList(growable: false);
    final hasAny = favorites.isNotEmpty || recents.isNotEmpty;

    final effectiveFilter = switch (_savedFilter) {
      _SavedResolutionFilter.favorites when favorites.isEmpty =>
        _SavedResolutionFilter.all,
      _SavedResolutionFilter.recents when recents.isEmpty =>
        _SavedResolutionFilter.all,
      final f => f,
    };

    final displayItems = <({ResolutionEntry entry, bool isFavorite})>[
      if (effectiveFilter != _SavedResolutionFilter.recents)
        for (final f in favorites) (entry: f, isFavorite: true),
      if (effectiveFilter != _SavedResolutionFilter.favorites)
        for (final r in recents) (entry: r, isFavorite: false),
    ];

    final showFadeHint = displayItems.length > 4;

    return AppPanelReveal(
      visible: hasAny,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: AppSoftContainer(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppSegmentedCardBar<_SavedResolutionFilter>(
                items: [
                  AppSegmentedItem(
                    value: _SavedResolutionFilter.all,
                    label: l10n.commonAll,
                  ),
                  AppSegmentedItem(
                    value: _SavedResolutionFilter.favorites,
                    label: l10n.resolutionFavoritesSection,
                  ),
                  AppSegmentedItem(
                    value: _SavedResolutionFilter.recents,
                    label: l10n.resolutionRecentsSection,
                  ),
                ],
                selectedValue: effectiveFilter,
                expand: true,
                fontSize: 12,
                itemPadding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.xs,
                ),
                onValueChanged: _setSavedFilter,
              ),
              const SizedBox(height: AppSpacing.sm),
              Stack(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 168),
                    child: SingleChildScrollView(
                      padding: EdgeInsets.only(
                        bottom: showFadeHint ? AppSpacing.xl : 0,
                      ),
                      child: Column(
                        children: [
                          for (var i = 0; i < displayItems.length; i += 2) ...[
                            if (i > 0) const SizedBox(height: AppSpacing.xsSm),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildSavedGridCard(
                                    context,
                                    displayItems[i].entry,
                                    isFavorite: displayItems[i].isFavorite,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.xsSm),
                                Expanded(
                                  child: i + 1 < displayItems.length
                                      ? _buildSavedGridCard(
                                          context,
                                          displayItems[i + 1].entry,
                                          isFavorite:
                                              displayItems[i + 1].isFavorite,
                                        )
                                      : const SizedBox.shrink(),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (showFadeHint)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: 28,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                colors.elevatedBackground,
                                colors.elevatedBackground.withValues(alpha: 0),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSavedGridCard(
    BuildContext context,
    ResolutionEntry entry, {
    required bool isFavorite,
  }) {
    return _SavedResolutionChip(
      key: ValueKey('resolution_saved_chip_${entry.key}'),
      entry: entry,
      isFavorite: isFavorite,
      isCurrent: entry.width == widget.width && entry.height == widget.height,
      onTap: () => _applyDimensions(entry.width, entry.height),
      onShowContextMenu: (pos) => _showRecordContextMenu(
        context,
        position: pos,
        entry: entry,
        isFavorite: isFavorite,
      ),
      onRename: isFavorite && widget.onRenameFavoriteEntry != null
          ? () => _openRenameDialog(context, entry)
          : null,
      onPromoteFavorite: !isFavorite && widget.onToggleFavoriteEntry != null
          ? () => widget.onToggleFavoriteEntry!(entry.width, entry.height)
          : null,
      onPrimaryAction: isFavorite
          ? (widget.onToggleFavoriteEntry != null
                ? () => widget.onToggleFavoriteEntry!(entry.width, entry.height)
                : null)
          : (widget.onRemoveRecentEntry != null
                ? () => widget.onRemoveRecentEntry!(entry.width, entry.height)
                : null),
    );
  }

  void _showRecordContextMenu(
    BuildContext context, {
    required Offset position,
    required ResolutionEntry entry,
    required bool isFavorite,
  }) {
    final l10n = context.l10n;
    final actions = <ContextMenuAction>[
      if (widget.onToggleFavoriteEntry != null)
        ContextMenuItem(
          icon: isFavorite ? Icons.star_outline_rounded : Icons.star_rounded,
          label: isFavorite
              ? l10n.resolutionFavoriteRemoveTooltip
              : l10n.resolutionFavoriteToggle,
          onTap: () => widget.onToggleFavoriteEntry!(entry.width, entry.height),
        ),
      if (widget.onRenameFavoriteEntry != null)
        ContextMenuItem(
          icon: Icons.edit_outlined,
          label: l10n.resolutionRenameLabel,
          onTap: () => _openRenameDialog(context, entry),
        ),
      if (!isFavorite && widget.onRemoveRecentEntry != null) ...[
        const ContextMenuDivider(),
        ContextMenuItem(
          icon: Icons.delete_outline_rounded,
          label: l10n.resolutionRemoveRecent,
          isDestructive: true,
          onTap: () => widget.onRemoveRecentEntry!(entry.width, entry.height),
        ),
      ],
    ];
    if (actions.isEmpty) return;
    showAppContextMenu(context, position: position, actions: actions);
  }

  Future<void> _openRenameDialog(
    BuildContext context,
    ResolutionEntry entry,
  ) async {
    final l10n = context.l10n;
    final nextLabel = await showAppPromptDialog(
      context,
      title: '${l10n.resolutionRenameLabel} (${entry.width}×${entry.height})',
      initialValue: entry.label,
      hintText: l10n.resolutionRenameHint,
      icon: Icons.star_rounded,
      allowEmpty: true,
    );
    if (nextLabel == null || !mounted) return;
    widget.onRenameFavoriteEntry?.call(entry.width, entry.height, nextLabel);
  }
}

/// 收藏/近期分辨率胶囊：自动换行永不截断，桌面悬停时右侧显性浮现快捷改名/收藏/移除按钮。
class _SavedResolutionChip extends StatefulWidget {
  final ResolutionEntry entry;
  final bool isFavorite;
  final bool isCurrent;
  final VoidCallback onTap;
  final ValueChanged<Offset> onShowContextMenu;
  final VoidCallback? onRename;
  final VoidCallback? onPromoteFavorite;
  final VoidCallback? onPrimaryAction;

  const _SavedResolutionChip({
    super.key,
    required this.entry,
    required this.isFavorite,
    required this.isCurrent,
    required this.onTap,
    required this.onShowContextMenu,
    this.onRename,
    this.onPromoteFavorite,
    this.onPrimaryAction,
  });

  @override
  State<_SavedResolutionChip> createState() => _SavedResolutionChipState();
}

class _SavedResolutionChipState extends State<_SavedResolutionChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final entry = widget.entry;
    final isCurrent = widget.isCurrent;
    final dimsText = '${entry.width}×${entry.height}';
    final subLabel = entry.label.isNotEmpty
        ? entry.label
        : (widget.isFavorite
              ? l10n.resolutionFavoritesSection
              : l10n.resolutionRecentsSection);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppContextMenuRegion(
        onShow: widget.onShowContextMenu,
        child: AppTactileSurface(
          tier: AppTactileTier.button,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(AppRadius.md),
          focusBorderRadius: BorderRadius.circular(AppRadius.md),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm + 2,
            vertical: AppSpacing.sm,
          ),
          backgroundColor: isCurrent
              ? colors.primaryTint
              : colors.cardBackground,
          hoverColor: isCurrent ? colors.primaryTint : colors.mutedBackground,
          borderColor: context.flatFallbackBorderColor,
          boxShadow: context.shadowControl,
          semanticButton: true,
          semanticSelected: isCurrent,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      dimsText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isCurrent ? colors.primary : colors.textPrimary,
                        fontFamily: AppTheme.monoFontFamily,
                        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: isCurrent
                            ? colors.primary.withValues(alpha: 0.8)
                            : colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              if (_hovered) ...[
                if (widget.isFavorite && widget.onRename != null)
                  _MiniChipAction(
                    icon: Icons.edit_outlined,
                    tooltip: l10n.resolutionRenameLabel,
                    color: colors.textSecondary,
                    onTap: widget.onRename!,
                  ),
                if (!widget.isFavorite && widget.onPromoteFavorite != null)
                  _MiniChipAction(
                    icon: Icons.star_outline_rounded,
                    tooltip: l10n.resolutionFavoriteToggle,
                    color: colors.primary,
                    onTap: widget.onPromoteFavorite!,
                  ),
                if (widget.onPrimaryAction != null)
                  _MiniChipAction(
                    icon: Icons.close_rounded,
                    tooltip: widget.isFavorite
                        ? l10n.resolutionFavoriteRemoveTooltip
                        : l10n.resolutionRemoveRecent,
                    color: colors.textMuted,
                    onTap: widget.onPrimaryAction!,
                  ),
              ] else
                Icon(
                  widget.isFavorite
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  size: 14,
                  color: widget.isFavorite ? colors.primary : colors.textMuted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniChipAction extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final Color color;
  final VoidCallback onTap;

  const _MiniChipAction({
    required this.icon,
    required this.tooltip,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return AppIconButton(
      icon: icon,
      tooltip: tooltip,
      variant: AppIconButtonVariant.ghost,
      size: 18,
      iconSize: 12,
      radius: AppRadius.xs,
      iconColor: color,
      onPressed: onTap,
    );
  }
}

/// 比例面板右上角双格 W : H 纯数字输入胶囊（光学居中 + 聚焦全选 + 整组失焦防误触）
class _CustomRatioInputField extends StatefulWidget {
  final TextEditingController widthController;
  final TextEditingController heightController;
  final FocusNode widthFocusNode;
  final FocusNode heightFocusNode;
  final void Function(String rawW, String rawH) onSubmitted;
  final VoidCallback onReset;

  const _CustomRatioInputField({
    required this.widthController,
    required this.heightController,
    required this.widthFocusNode,
    required this.heightFocusNode,
    required this.onSubmitted,
    required this.onReset,
  });

  @override
  State<_CustomRatioInputField> createState() => _CustomRatioInputFieldState();
}

class _CustomRatioInputFieldState extends State<_CustomRatioInputField> {
  static final RegExp _separatorPattern = RegExp(r'[:：/xX×]');

  bool _isFocused = false;
  String _initialW = '';
  String _initialH = '';
  bool _submittedOnAction = false;

  @override
  void initState() {
    super.initState();
    widget.widthFocusNode.addListener(_handleWidthFocus);
    widget.heightFocusNode.addListener(_handleHeightFocus);
  }

  @override
  void didUpdateWidget(covariant _CustomRatioInputField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.widthFocusNode, widget.widthFocusNode)) {
      oldWidget.widthFocusNode.removeListener(_handleWidthFocus);
      widget.widthFocusNode.addListener(_handleWidthFocus);
    }
    if (!identical(oldWidget.heightFocusNode, widget.heightFocusNode)) {
      oldWidget.heightFocusNode.removeListener(_handleHeightFocus);
      widget.heightFocusNode.addListener(_handleHeightFocus);
    }
  }

  @override
  void dispose() {
    widget.widthFocusNode.removeListener(_handleWidthFocus);
    widget.heightFocusNode.removeListener(_handleHeightFocus);
    super.dispose();
  }

  void _selectAll(TextEditingController controller, FocusNode node) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !node.hasFocus) return;
      final text = controller.text;
      controller.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.length,
      );
    });
  }

  void _handleWidthFocus() {
    if (widget.widthFocusNode.hasFocus) {
      _selectAll(widget.widthController, widget.widthFocusNode);
    }
  }

  void _handleHeightFocus() {
    if (widget.heightFocusNode.hasFocus) {
      _selectAll(widget.heightController, widget.heightFocusNode);
    }
  }

  void _handleGroupFocusChange(bool hasFocus) {
    if (!mounted) return;
    if (_isFocused != hasFocus) {
      setState(() => _isFocused = hasFocus);
    }
    if (hasFocus) {
      _initialW = widget.widthController.text;
      _initialH = widget.heightController.text;
      _submittedOnAction = false;
      return;
    }
    if (_submittedOnAction) {
      _submittedOnAction = false;
      return;
    }
    final curW = widget.widthController.text;
    final curH = widget.heightController.text;
    if (curW != _initialW || curH != _initialH) {
      widget.onSubmitted(curW, curH);
    } else {
      widget.onReset();
    }
  }

  Widget _buildPartField({
    required Key fieldKey,
    required TextEditingController controller,
    required FocusNode focusNode,
    required TextInputAction textInputAction,
    required ValueChanged<String> onSubmitted,
    required AppColorsExtension colors,
  }) {
    return Expanded(
      child: TextField(
        key: fieldKey,
        controller: controller,
        focusNode: focusNode,
        maxLines: 1,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: textInputAction,
        textAlign: TextAlign.center,
        style: AppTheme.monoStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
          color: colors.textPrimary,
        ),
        decoration: const InputDecoration(
          isDense: true,
          contentPadding: EdgeInsets.zero,
          filled: false,
          hoverColor: Colors.transparent,
          border: InputBorder.none,
          focusedBorder: InputBorder.none,
          enabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
        ),
        onSubmitted: onSubmitted,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Focus(
      skipTraversal: true,
      onFocusChange: _handleGroupFocusChange,
      child: AppNumericInputFrame(
        width: 118,
        height: 32,
        radius: AppRadius.smMd,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        isFocused: _isFocused,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildPartField(
              fieldKey: const ValueKey('resolution_custom_ratio_w_input'),
              controller: widget.widthController,
              focusNode: widget.widthFocusNode,
              textInputAction: TextInputAction.next,
              colors: colors,
              onSubmitted: (val) {
                if (_separatorPattern.hasMatch(val)) {
                  _submittedOnAction = true;
                  widget.onSubmitted(val, '');
                  FocusScope.of(context).unfocus();
                } else {
                  widget.heightFocusNode.requestFocus();
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              child: Text(
                ':',
                style: AppTheme.monoStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: colors.textMuted,
                ),
              ),
            ),
            _buildPartField(
              fieldKey: const ValueKey('resolution_custom_ratio_h_input'),
              controller: widget.heightController,
              focusNode: widget.heightFocusNode,
              textInputAction: TextInputAction.done,
              colors: colors,
              onSubmitted: (val) {
                _submittedOnAction = true;
                widget.onSubmitted(widget.widthController.text, val);
                FocusScope.of(context).unfocus();
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolutionGridCell extends StatelessWidget {
  final String label;
  final bool selected;
  final bool dimmed;
  final VoidCallback? onTap;

  const _ResolutionGridCell({
    super.key,
    required this.label,
    required this.selected,
    this.dimmed = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onTap != null;
    return AppTactileSurface(
      tier: AppTactileTier.button,
      enabled: enabled,
      onTap: onTap,
      height: 34,
      borderRadius: BorderRadius.circular(AppRadius.smMd),
      focusBorderRadius: BorderRadius.circular(AppRadius.smMd),
      backgroundColor: selected
          ? colors.primaryTint
          : (dimmed ? colors.mutedBackground : colors.cardBackground),
      hoverColor: selected ? colors.primaryTint : colors.mutedBackground,
      borderColor: dimmed ? null : context.flatFallbackBorderColor,
      boxShadow: dimmed ? null : context.shadowControl,
      semanticButton: true,
      semanticSelected: selected,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          style: AppTheme.monoStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? colors.primary
                : (dimmed
                      ? colors.textMuted.withValues(alpha: 0.55)
                      : colors.textPrimary),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    );
  }
}
