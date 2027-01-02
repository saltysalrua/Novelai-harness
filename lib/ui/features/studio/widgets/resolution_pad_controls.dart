part of 'resolution_pad_picker.dart';

/// 分辨率选择器顶栏、预设方向行、W×H 手动输入条、收藏切换键与比例/像素摘要
extension _ResolutionPadControlsExt on _ResolutionPadPickerState {
  /// 1. 顶栏：标题 + Opus 免费/需点数徽章 + 右侧紧凑 [手写板 | 比例像素] 模式切换
  /// 空间收窄时优先隐藏 Opus 徽章，保证「分辨率」标题完整显示
  Widget _buildHeaderBar(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    final costBadgeLabel = widget.isOpusFree
        ? l10n.opusFree
        : l10n.inpaintPointsShort;

    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final showBadge =
                  widget.showCostBadge &&
                  () {
                    final titleWidth = _measureSingleLineWidth(
                      context,
                      l10n.resolutionTitle,
                      titleStyle,
                    );
                    final badgeTextWidth = _measureSingleLineWidth(
                      context,
                      costBadgeLabel,
                      const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    );
                    // 预留 AppBadge 水平内边距、1px 边框与标题间距
                    const badgeChromeWidth = 18.0;
                    return constraints.maxWidth >=
                        titleWidth +
                            AppSpacing.sm +
                            badgeTextWidth +
                            badgeChromeWidth;
                  }();

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      l10n.resolutionTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    ),
                  ),
                  if (showBadge) ...[
                    const SizedBox(width: AppSpacing.sm),
                    AppBadge(
                      label: costBadgeLabel,
                      variant: widget.isOpusFree
                          ? AppBadgeVariant.success
                          : AppBadgeVariant.warning,
                      fontSize: 10,
                    ),
                  ],
                ],
              );
            },
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        AppSegmentedCardBar<_ResolutionInputMode>(
          key: const ValueKey('resolution_mode_switcher'),
          items: [
            AppSegmentedItem<_ResolutionInputMode>(
              key: const ValueKey('resolution_mode_pad'),
              value: _ResolutionInputMode.pad,
              label: l10n.resolutionModePad,
            ),
            AppSegmentedItem<_ResolutionInputMode>(
              key: const ValueKey('resolution_mode_ratio_mp'),
              value: _ResolutionInputMode.ratioMp,
              label: l10n.resolutionModeRatioMp,
            ),
          ],
          selectedValue: _inputMode,
          expand: false,
          itemPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          fontSize: 12,
          onValueChanged: _setInputMode,
        ),
      ],
    );
  }

  /// 2. 官方预设下拉 + 集成式无框方向分段按钮
  Widget _buildPresetAndOrientationRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return ValueListenableBuilder<({int width, int height, bool isDragging})>(
      valueListenable: _previewNotifier,
      builder: (context, preview, _) {
        final category = ResolutionCategory.fromDimensions(
          preview.width,
          preview.height,
        );
        final orientation = ResolutionOrientation.fromDimensions(
          preview.width,
          preview.height,
        );
        return Row(
          children: [
            Expanded(
              child: AppDropdown<ResolutionCategory>.simple(
                value: category,
                variant: AppDropdownVariant.tonal,
                height: 36,
                items: ResolutionCategory.values,
                labelOf: (cat) => cat.label,
                onChanged: (cat) {
                  if (cat != ResolutionCategory.custom) {
                    var targetOrientation = orientation;
                    if (!ResolutionPresetHelper.supportsSquare(cat) &&
                        targetOrientation == ResolutionOrientation.square) {
                      targetOrientation = ResolutionOrientation.landscape;
                    }
                    final (w, h) = ResolutionPresetHelper.getDimensions(
                      cat,
                      targetOrientation,
                    );
                    _applyDimensions(w, h);
                  }
                },
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Container(
              height: 36,
              padding: const EdgeInsets.all(AppSpacing.xxs),
              decoration: BoxDecoration(
                color: colors.mutedBackground,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: context.surfaceBorder,
                boxShadow: context.shadowControl,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _buildOrientationButton(
                    icon: Icons.crop_landscape_rounded,
                    tooltip: l10n.resolutionOrientationLandscape,
                    isSelected: orientation == ResolutionOrientation.landscape,
                    onTap: () {
                      final cat = category == ResolutionCategory.custom
                          ? ResolutionCategory.normal
                          : category;
                      final (w, h) = ResolutionPresetHelper.getDimensions(
                        cat,
                        ResolutionOrientation.landscape,
                      );
                      _applyDimensions(w, h);
                    },
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  _buildOrientationButton(
                    icon: Icons.crop_portrait_rounded,
                    tooltip: l10n.resolutionOrientationPortrait,
                    isSelected: orientation == ResolutionOrientation.portrait,
                    onTap: () {
                      final cat = category == ResolutionCategory.custom
                          ? ResolutionCategory.normal
                          : category;
                      final (w, h) = ResolutionPresetHelper.getDimensions(
                        cat,
                        ResolutionOrientation.portrait,
                      );
                      _applyDimensions(w, h);
                    },
                  ),
                  const SizedBox(width: AppSpacing.xxs),
                  _buildOrientationButton(
                    icon: Icons.crop_square_rounded,
                    tooltip: ResolutionPresetHelper.supportsSquare(category)
                        ? l10n.resolutionOrientationSquare
                        : l10n.resolutionOrientationSquareDisabled,
                    isSelected: orientation == ResolutionOrientation.square,
                    onTap: ResolutionPresetHelper.supportsSquare(category)
                        ? () {
                            final cat = category == ResolutionCategory.custom
                                ? ResolutionCategory.normal
                                : category;
                            final (w, h) = ResolutionPresetHelper.getDimensions(
                              cat,
                              ResolutionOrientation.square,
                            );
                            _applyDimensions(w, h);
                          }
                        : null,
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildOrientationButton({
    required IconData icon,
    required String tooltip,
    required bool isSelected,
    required VoidCallback? onTap,
  }) {
    final colors = context.colors;
    final isEnabled = onTap != null;
    final isDark = context.isDarkMode;
    return AppIconButton(
      icon: icon,
      tooltip: tooltip,
      size: 30,
      iconSize: 17,
      radius: AppRadius.smMd,
      variant: AppIconButtonVariant.ghost,
      enabled: isEnabled,
      onPressed: onTap,
      backgroundColor: isEnabled && isSelected
          ? (isDark ? colors.elevatedBackground : colors.cardBackground)
          : Colors.transparent,
      iconColor: isEnabled
          ? (isSelected ? colors.primary : colors.textSecondary)
          : colors.textMuted.withValues(alpha: AppOpacity.disabled),
    );
  }

  /// 3. 统一浅底尺寸条 (W / ⇄ / H) + 右侧独立等高收藏键
  Widget _buildDimensionInputRow(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isFav = _isCurrentFavorite;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            decoration: BoxDecoration(
              color: colors.mutedBackground,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: context.surfaceBorder,
              boxShadow: context.shadowControl,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _DimensionInputField(
                    prefix: 'W',
                    controller: _widthController,
                    focusNode: _widthFocusNode,
                    onSubmitted: (val) {
                      final parsed = int.tryParse(val) ?? widget.width;
                      _applyDimensions(parsed, widget.height);
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.xs,
                  ),
                  child: AppIconButton(
                    icon: Icons.swap_horiz_rounded,
                    tooltip: l10n.resolutionSwapTooltip,
                    size: 30,
                    iconSize: 16,
                    radius: AppRadius.pill,
                    variant: AppIconButtonVariant.outlined,
                    iconColor: colors.primary,
                    onPressed: _swapDimensions,
                  ),
                ),
                Expanded(
                  child: _DimensionInputField(
                    prefix: 'H',
                    controller: _heightController,
                    focusNode: _heightFocusNode,
                    onSubmitted: (val) {
                      final parsed = int.tryParse(val) ?? widget.height;
                      _applyDimensions(widget.width, parsed);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.onToggleFavorite != null) ...[
          const SizedBox(width: AppSpacing.sm),
          () {
            const measureStyle = TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
            );
            final maxLabelWidth = max(
              _measureSingleLineWidth(
                context,
                l10n.resolutionFavoriteShort,
                measureStyle,
              ),
              _measureSingleLineWidth(
                context,
                l10n.resolutionFavoritedShort,
                measureStyle,
              ),
            );
            // 按「收藏 / 已收藏」较长文案锁定按钮宽度，切换态零抖动不挤压左侧尺寸条
            final fixedButtonWidth =
                maxLabelWidth.ceilToDouble() +
                16 +
                AppSpacing.xs +
                AppSpacing.md * 2 +
                2;
            return AppTactileSurface(
              key: const ValueKey('resolution_favorite_toggle_button'),
              tier: AppTactileTier.button,
              onTap: () => _handleToggleCurrentFavorite(context),
              width: fixedButtonWidth,
              height: 40,
              alignment: Alignment.center,
              borderRadius: BorderRadius.circular(AppRadius.md),
              focusBorderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              backgroundColor: isFav
                  ? colors.primaryTint
                  : colors.mutedBackground,
              hoverColor: isFav ? colors.primaryTint : context.mutedHoverColor,
              borderColor: context.surfaceBorderColor,
              boxShadow: context.shadowControl,
              semanticButton: true,
              semanticSelected: isFav,
              semanticLabel: isFav
                  ? l10n.resolutionFavoriteRemoveTooltip
                  : l10n.resolutionFavoriteAddTooltip,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIconSwap(
                    swapKey: isFav,
                    enableBlur: false,
                    child: Icon(
                      isFav ? Icons.star_rounded : Icons.star_outline_rounded,
                      key: ValueKey<bool>(isFav),
                      size: 16,
                      color: isFav ? colors.primary : colors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(
                    child: AppTextSwap(
                      text: isFav
                          ? l10n.resolutionFavoritedShort
                          : l10n.resolutionFavoriteShort,
                      swapKey: isFav,
                      maxLines: 1,
                      overflow: TextOverflow.clip,
                      enableBlur: false,
                      alignment: Alignment.center,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isFav ? FontWeight.w600 : FontWeight.w500,
                        color: isFav ? colors.primary : colors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }(),
        ],
      ],
    );
  }

  /// 比例与像素总量极简等宽摘要（仅局部监听预览尺寸，零整行 rebuild）
  Widget _buildRatioAndMpSummary(BuildContext context) {
    final colors = context.colors;

    return Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
        child:
            ValueListenableBuilder<({int width, int height, bool isDragging})>(
              valueListenable: _previewNotifier,
              builder: (context, preview, _) {
                final label = _computeRatioAndMp(preview.width, preview.height);
                final style = TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: colors.textSecondary,
                  fontFamily: AppTheme.monoFontFamily,
                  fontFamilyFallback: AppTheme.monoFontFamilyFallback,
                  fontFeatures: const [FontFeature.tabularFigures()],
                );
                if (preview.isDragging) {
                  return Text(label, style: style);
                }
                return AppTextSwap(
                  text: label,
                  enableBlur: false,
                  alignment: Alignment.centerRight,
                  style: style,
                );
              },
            ),
      ),
    );
  }
}

/// 宽/高数值输入胶囊 (前缀 W/H + 居中数字输入)
class _DimensionInputField extends StatefulWidget {
  final String prefix;
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onSubmitted;

  const _DimensionInputField({
    required this.prefix,
    required this.controller,
    required this.focusNode,
    required this.onSubmitted,
  });

  @override
  State<_DimensionInputField> createState() => _DimensionInputFieldState();
}

class _DimensionInputFieldState extends State<_DimensionInputField> {
  bool _isFocused = false;
  String _initialText = '';
  bool _submittedOnAction = false;

  void _selectAllText() {
    final text = widget.controller.text;
    widget.controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: text.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedContainer(
      duration: AppMotion.resolveDuration(context, AppMotionDurations.quick),
      curve: AppMotionCurves.smoothOut,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
      decoration: BoxDecoration(
        color: _isFocused ? colors.cardBackground : Colors.transparent,
        borderRadius: BorderRadius.circular(AppRadius.smMd),
        border: _isFocused
            ? Border.all(color: colors.primary, width: 1.5)
            : null,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            widget.prefix,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.textMuted,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Focus(
              onFocusChange: (hasFocus) {
                if (_isFocused != hasFocus) {
                  setState(() => _isFocused = hasFocus);
                }
                if (hasFocus) {
                  _initialText = widget.controller.text;
                  _submittedOnAction = false;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && widget.focusNode.hasFocus) {
                      _selectAllText();
                    }
                  });
                } else if (!_submittedOnAction &&
                    widget.controller.text != _initialText) {
                  widget.onSubmitted(widget.controller.text);
                }
              },
              child: AppTextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                borderless: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                textAlign: TextAlign.center,
                style: AppTheme.monoStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textPrimary,
                ),
                onSubmitted: (val) {
                  _submittedOnAction = true;
                  widget.onSubmitted(val);
                  widget.focusNode.unfocus();
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
