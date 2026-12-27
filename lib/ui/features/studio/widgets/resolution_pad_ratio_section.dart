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

        return Column(
          key: const ValueKey('resolution_ratio_mp_panel'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. 比例小标题行 + 右侧紧凑自定义 W:H 输入（无多余外框、不重复交换按钮）
            Row(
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
                AppNumericInputFrame(
                  width: 66,
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: TextField(
                    key: const ValueKey('resolution_custom_ratio_input'),
                    controller: _customRatioController,
                    focusNode: _customRatioFocusNode,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      fontFamily: AppTheme.monoFontFamily,
                      fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                      color: colors.textPrimary,
                    ),
                    decoration: const InputDecoration(
                      contentPadding: EdgeInsets.zero,
                      isDense: true,
                      filled: false,
                      hoverColor: Colors.transparent,
                      border: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      enabledBorder: InputBorder.none,
                    ),
                    onSubmitted: _submitCustomRatio,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // 2. 规整 2 × 4 等宽比例网格（严格对齐，不乱折行）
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
                      ? colors.primaryTint
                      : colors.mutedBackground,
                  hoverColor: _lockOpusFree
                      ? colors.primaryTint
                      : colors.borderSubtle,
                  borderColor: _lockOpusFree
                      ? colors.primary.withValues(alpha: 0.4)
                      : Colors.transparent,
                  semanticButton: true,
                  semanticSelected: _lockOpusFree,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _lockOpusFree
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        size: 11,
                        color: _lockOpusFree
                            ? colors.primary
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
                              ? colors.primary
                              : colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),

            // 4. 5 等分满宽快捷像素档位（免费锁定下超限档位弱化，点击自动解锁）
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
                          ResolutionMath.quickMegapixelPresets[i] * 1000000.0 >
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
      onTap: () => _applyMegapixels(mp),
    );
  }

  Widget _buildSavedResolutionsStrip(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final favorites = widget.favoriteResolutions;
    final favKeys = {for (final f in favorites) f.key};
    final recents = widget.recentResolutions
        .where((r) => !favKeys.contains(r.key))
        .take(4)
        .toList();
    final hasAny = favorites.isNotEmpty || recents.isNotEmpty;

    return AppPanelReveal(
      visible: hasAny,
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (favorites.isNotEmpty) ...[
              Row(
                children: [
                  Icon(Icons.star_rounded, size: 12, color: colors.primary),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    '${l10n.resolutionFavoritesSection} · ${favorites.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final entry in favorites)
                    _SavedResolutionChip(
                      key: ValueKey('resolution_saved_chip_${entry.key}'),
                      entry: entry,
                      isFavorite: true,
                      isCurrent:
                          entry.width == widget.width &&
                          entry.height == widget.height,
                      onTap: () => _applyDimensions(entry.width, entry.height),
                      onShowContextMenu: (pos) => _showRecordContextMenu(
                        context,
                        position: pos,
                        entry: entry,
                        isFavorite: true,
                      ),
                      onRename: widget.onRenameFavoriteEntry != null
                          ? () => _openRenameDialog(context, entry)
                          : null,
                      onPrimaryAction: widget.onToggleFavoriteEntry != null
                          ? () => widget.onToggleFavoriteEntry!(
                              entry.width,
                              entry.height,
                            )
                          : null,
                    ),
                ],
              ),
            ],
            if (favorites.isNotEmpty && recents.isNotEmpty)
              const SizedBox(height: AppSpacing.sm),
            if (recents.isNotEmpty) ...[
              Row(
                children: [
                  Icon(
                    Icons.history_rounded,
                    size: 12,
                    color: colors.textMuted,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    l10n.resolutionRecentsSection,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: colors.textMuted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 5,
                runSpacing: 5,
                children: [
                  for (final entry in recents)
                    _SavedResolutionChip(
                      key: ValueKey('resolution_saved_chip_${entry.key}'),
                      entry: entry,
                      isFavorite: false,
                      isCurrent:
                          entry.width == widget.width &&
                          entry.height == widget.height,
                      onTap: () => _applyDimensions(entry.width, entry.height),
                      onShowContextMenu: (pos) => _showRecordContextMenu(
                        context,
                        position: pos,
                        entry: entry,
                        isFavorite: false,
                      ),
                      onPromoteFavorite: widget.onToggleFavoriteEntry != null
                          ? () => widget.onToggleFavoriteEntry!(
                              entry.width,
                              entry.height,
                            )
                          : null,
                      onPrimaryAction: widget.onRemoveRecentEntry != null
                          ? () => widget.onRemoveRecentEntry!(
                              entry.width,
                              entry.height,
                            )
                          : null,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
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
    final nextLabel = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AppPromptDialog(
        title: '${l10n.resolutionRenameLabel} (${entry.width}×${entry.height})',
        initialValue: entry.label,
        hintText: l10n.resolutionRenameHint,
        icon: Icons.star_rounded,
        allowEmpty: true,
      ),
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
    final hasLabel = entry.label.isNotEmpty;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppContextMenuRegion(
        onShow: widget.onShowContextMenu,
        child: AppTactileSurface(
          tier: AppTactileTier.button,
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          focusBorderRadius: BorderRadius.circular(AppRadius.sm),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          backgroundColor: isCurrent
              ? colors.primaryTint
              : colors.mutedBackground,
          hoverColor: isCurrent ? colors.primaryTint : colors.borderSubtle,
          borderColor: isCurrent
              ? colors.primary.withValues(alpha: 0.45)
              : Colors.transparent,
          semanticButton: true,
          semanticSelected: isCurrent,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasLabel) ...[
                Text(
                  entry.label,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: isCurrent ? colors.primary : colors.textPrimary,
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              Text(
                dimsText,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isCurrent && !hasLabel
                      ? FontWeight.w600
                      : FontWeight.w500,
                  color: isCurrent
                      ? colors.primary.withValues(alpha: hasLabel ? 0.85 : 1.0)
                      : (hasLabel ? colors.textMuted : colors.textSecondary),
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                ),
              ),
              if (_hovered) ...[
                if (widget.isFavorite && widget.onRename != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _MiniChipAction(
                    icon: Icons.edit_outlined,
                    tooltip: l10n.resolutionRenameLabel,
                    color: colors.textSecondary,
                    onTap: widget.onRename!,
                  ),
                ],
                if (!widget.isFavorite && widget.onPromoteFavorite != null) ...[
                  const SizedBox(width: AppSpacing.xs),
                  _MiniChipAction(
                    icon: Icons.star_outline_rounded,
                    tooltip: l10n.resolutionFavoriteToggle,
                    color: colors.primary,
                    onTap: widget.onPromoteFavorite!,
                  ),
                ],
                if (widget.onPrimaryAction != null) ...[
                  const SizedBox(width: 2),
                  _MiniChipAction(
                    icon: Icons.close_rounded,
                    tooltip: widget.isFavorite
                        ? l10n.resolutionFavoriteRemoveTooltip
                        : l10n.resolutionRemoveRecent,
                    color: colors.textMuted,
                    onTap: widget.onPrimaryAction!,
                  ),
                ],
              ],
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

class _ResolutionGridCell extends StatelessWidget {
  final String label;
  final bool selected;
  final bool dimmed;
  final VoidCallback onTap;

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
    return AppTactileSurface(
      tier: AppTactileTier.button,
      onTap: onTap,
      height: 30,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      focusBorderRadius: BorderRadius.circular(AppRadius.sm),
      backgroundColor: selected ? colors.primaryTint : colors.mutedBackground,
      hoverColor: selected ? colors.primaryTint : colors.borderSubtle,
      borderColor: selected
          ? colors.primary.withValues(alpha: 0.45)
          : Colors.transparent,
      semanticButton: true,
      semanticSelected: selected,
      child: Center(
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected
                ? colors.primary
                : (dimmed
                      ? colors.textMuted.withValues(alpha: 0.6)
                      : colors.textSecondary),
            fontFamily: AppTheme.monoFontFamily,
            fontFamilyFallback: AppTheme.monoFontFamilyFallback,
          ),
        ),
      ),
    );
  }
}
