import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_theme.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_context_menu_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

part 'resolution_pad_ratio_section.dart';

enum _ResolutionInputMode { pad, ratioMp }

enum _SavedResolutionFilter { all, favorites, recents }

/// Notion 浅色风格与 2D 可视化交互手写板 + 比例像素模式相结合的分辨率选择器
class ResolutionPadPicker extends StatefulWidget {
  final int width;
  final int height;
  final bool isOpusFree;
  final bool showCostBadge;
  final bool defaultOpusFreeLock;
  final bool? isRatioMpMode;
  final ValueChanged<bool>? onRatioMpModeChanged;
  final bool? opusFreeLocked;
  final ValueChanged<bool>? onOpusFreeLockedChanged;
  final List<ResolutionEntry> favoriteResolutions;
  final List<ResolutionEntry> recentResolutions;
  final ValueChanged<({int width, int height})> onChanged;
  final VoidCallback? onToggleFavorite;
  final void Function(int width, int height)? onToggleFavoriteEntry;
  final void Function(int width, int height, String label)?
  onRenameFavoriteEntry;
  final void Function(int width, int height)? onRemoveRecentEntry;

  const ResolutionPadPicker({
    super.key,
    required this.width,
    required this.height,
    this.isOpusFree = false,
    this.showCostBadge = true,
    this.defaultOpusFreeLock = false,
    this.isRatioMpMode,
    this.onRatioMpModeChanged,
    this.opusFreeLocked,
    this.onOpusFreeLockedChanged,
    this.favoriteResolutions = const [],
    this.recentResolutions = const [],
    required this.onChanged,
    this.onToggleFavorite,
    this.onToggleFavoriteEntry,
    this.onRenameFavoriteEntry,
    this.onRemoveRecentEntry,
  });

  @override
  State<ResolutionPadPicker> createState() => _ResolutionPadPickerState();
}

class _ResolutionPadPickerState extends State<ResolutionPadPicker> {
  static const int _snap = 64;
  static const int _padMax = 2048;

  String? _dragMode; // 'corner', 'top', 'right', 'both'
  bool _hasDragPreview = false;
  _ResolutionInputMode _localInputMode = _ResolutionInputMode.pad;
  _SavedResolutionFilter _savedFilter = _SavedResolutionFilter.all;
  bool _localLockOpusFree = false;

  _ResolutionInputMode get _inputMode {
    final controlled = widget.isRatioMpMode;
    if (controlled == null) return _localInputMode;
    return controlled ? _ResolutionInputMode.ratioMp : _ResolutionInputMode.pad;
  }

  bool get _lockOpusFree {
    final locked = widget.opusFreeLocked ?? _localLockOpusFree;
    return locked && widget.isOpusFree;
  }

  late final ValueNotifier<({int width, int height, bool isDragging})>
  _previewNotifier;

  int get _width => _previewNotifier.value.width;
  int get _height => _previewNotifier.value.height;

  late TextEditingController _widthController;
  late TextEditingController _heightController;
  late TextEditingController _ratioWController;
  late TextEditingController _ratioHController;
  final FocusNode _widthFocusNode = FocusNode();
  final FocusNode _heightFocusNode = FocusNode();
  final FocusNode _ratioWFocusNode = FocusNode();
  final FocusNode _ratioHFocusNode = FocusNode();

  bool get _hasRatioFocus =>
      _ratioWFocusNode.hasFocus || _ratioHFocusNode.hasFocus;

  @override
  void initState() {
    super.initState();
    _localInputMode = (widget.isRatioMpMode ?? false)
        ? _ResolutionInputMode.ratioMp
        : _ResolutionInputMode.pad;
    _localLockOpusFree =
        widget.opusFreeLocked ??
        (widget.defaultOpusFreeLock && widget.isOpusFree);
    _previewNotifier = ValueNotifier((
      width: widget.width,
      height: widget.height,
      isDragging: false,
    ));
    _widthController = TextEditingController(text: '${widget.width}');
    _heightController = TextEditingController(text: '${widget.height}');
    final ratioParts = ResolutionMath.splitAspectRatio(
      widget.width,
      widget.height,
    );
    _ratioWController = TextEditingController(text: ratioParts.w);
    _ratioHController = TextEditingController(text: ratioParts.h);
  }

  void _syncRatioControllers(int width, int height) {
    final parts = ResolutionMath.splitAspectRatio(width, height);
    if (_ratioWController.text != parts.w) {
      _ratioWController.text = parts.w;
    }
    if (_ratioHController.text != parts.h) {
      _ratioHController.text = parts.h;
    }
  }

  @override
  void didUpdateWidget(ResolutionPadPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragMode == null) {
      final expectedW = '${widget.width}';
      if (oldWidget.width != widget.width ||
          (!_widthFocusNode.hasFocus && _widthController.text != expectedW)) {
        _widthController.text = expectedW;
      }
      final expectedH = '${widget.height}';
      if (oldWidget.height != widget.height ||
          (!_heightFocusNode.hasFocus && _heightController.text != expectedH)) {
        _heightController.text = expectedH;
      }
      if ((oldWidget.width != widget.width ||
              oldWidget.height != widget.height) &&
          !_hasRatioFocus) {
        _syncRatioControllers(widget.width, widget.height);
      }
      final current = _previewNotifier.value;
      if (current.width != widget.width ||
          current.height != widget.height ||
          current.isDragging) {
        _previewNotifier.value = (
          width: widget.width,
          height: widget.height,
          isDragging: false,
        );
      }
    }
  }

  @override
  void dispose() {
    _previewNotifier.dispose();
    _widthController.dispose();
    _heightController.dispose();
    _ratioWController.dispose();
    _ratioHController.dispose();
    _widthFocusNode.dispose();
    _heightFocusNode.dispose();
    _ratioWFocusNode.dispose();
    _ratioHFocusNode.dispose();
    super.dispose();
  }

  void _setInputMode(_ResolutionInputMode mode) {
    if (_inputMode == mode) return;
    final isRatioMp = mode == _ResolutionInputMode.ratioMp;
    if (widget.isRatioMpMode == null) {
      setState(() => _localInputMode = mode);
    } else {
      _localInputMode = mode;
    }
    widget.onRatioMpModeChanged?.call(isRatioMp);
  }

  void _applyAspectRatio(double ratio) {
    final lockFree = _lockOpusFree;
    final currentMp = lockFree
        ? (ResolutionMath.opusFreeMaxPixels / 1000000.0)
        : (widget.width * widget.height) / 1000000.0;
    final solved = ResolutionMath.solve(
      aspectRatio: ratio,
      targetMegapixels: currentMp,
      clampToOpusFree: lockFree,
    );
    _applyDimensions(solved.width, solved.height);
    _syncRatioControllers(solved.width, solved.height);
  }

  void _submitSplitAspectRatio(String rawW, String rawH) {
    final trimmedW = rawW.trim();
    final trimmedH = rawH.trim();
    double? parsed;
    if (RegExp(r'[:：/xX×]').hasMatch(trimmedW)) {
      parsed = ResolutionMath.parseAspectRatio(trimmedW);
    } else if (RegExp(r'[:：/xX×]').hasMatch(trimmedH)) {
      parsed = ResolutionMath.parseAspectRatio(trimmedH);
    } else {
      final w = double.tryParse(trimmedW);
      final h = double.tryParse(trimmedH);
      if (w != null &&
          h != null &&
          w.isFinite &&
          h.isFinite &&
          w > 0 &&
          h > 0) {
        parsed = w / h;
      }
    }
    if (parsed == null) {
      _syncRatioControllers(widget.width, widget.height);
      return;
    }
    _applyAspectRatio(parsed);
  }

  void _applyMegapixels(double targetMp) {
    if (_lockOpusFree &&
        targetMp * 1000000.0 > ResolutionMath.opusFreeMaxPixels) {
      return;
    }
    final ratio = widget.width / widget.height;
    final solved = ResolutionMath.solve(
      aspectRatio: ratio,
      targetMegapixels: targetMp,
      clampToOpusFree: _lockOpusFree,
    );
    _applyDimensions(solved.width, solved.height);
  }

  void _previewMegapixels(double targetMp) {
    final ratio = widget.width / widget.height;
    final solved = ResolutionMath.solve(
      aspectRatio: ratio,
      targetMegapixels: targetMp,
      clampToOpusFree: _lockOpusFree,
    );
    _widthController.text = '${solved.width}';
    _heightController.text = '${solved.height}';
    _previewNotifier.value = (
      width: solved.width,
      height: solved.height,
      isDragging: true,
    );
  }

  void _commitMegapixels(double targetMp) {
    final ratio = widget.width / widget.height;
    final solved = ResolutionMath.solve(
      aspectRatio: ratio,
      targetMegapixels: targetMp,
      clampToOpusFree: _lockOpusFree,
    );
    _applyDimensions(solved.width, solved.height);
  }

  void _toggleOpusFreeLock(bool locked) {
    if (widget.opusFreeLocked == null) {
      setState(() => _localLockOpusFree = locked);
    } else {
      _localLockOpusFree = locked;
    }
    widget.onOpusFreeLockedChanged?.call(locked);
    if (locked &&
        widget.width * widget.height > ResolutionMath.opusFreeMaxPixels) {
      final solved = ResolutionMath.solve(
        aspectRatio: widget.width / widget.height,
        targetMegapixels: ResolutionMath.opusFreeMaxPixels / 1000000.0,
        clampToOpusFree: true,
      );
      _applyDimensions(solved.width, solved.height);
    }
  }

  void _applyDimensions(int w, int h) {
    final clampedW = ((w / _snap).round() * _snap).clamp(_snap, _padMax);
    final clampedH = ((h / _snap).round() * _snap).clamp(_snap, _padMax);
    final dimensions = (width: clampedW, height: clampedH);
    if (_dragMode != null) {
      _hasDragPreview = true;
      final current = _previewNotifier.value;
      if (current.width == clampedW &&
          current.height == clampedH &&
          current.isDragging) {
        return;
      }
      _widthController.text = '$clampedW';
      _heightController.text = '$clampedH';
      // 高频拖拽仅通过 ValueNotifier 驱动前景画布与局部标签，松手后才提交 ViewModel。
      _previewNotifier.value = (
        width: clampedW,
        height: clampedH,
        isDragging: true,
      );
    } else {
      _widthController.text = '$clampedW';
      _heightController.text = '$clampedH';
      _previewNotifier.value = (
        width: clampedW,
        height: clampedH,
        isDragging: false,
      );
      widget.onChanged(dimensions);
    }
  }

  void _finishDrag({bool cancelled = false}) {
    final shouldCommit = !cancelled && _hasDragPreview;
    final preview = _previewNotifier.value;
    _dragMode = null;
    _hasDragPreview = false;
    if (shouldCommit) {
      _previewNotifier.value = (
        width: preview.width,
        height: preview.height,
        isDragging: false,
      );
      widget.onChanged((width: preview.width, height: preview.height));
    } else {
      _widthController.text = '${widget.width}';
      _heightController.text = '${widget.height}';
      _previewNotifier.value = (
        width: widget.width,
        height: widget.height,
        isDragging: false,
      );
    }
  }

  void _swapDimensions() {
    _applyDimensions(widget.height, widget.width);
  }

  void _setSavedFilter(_SavedResolutionFilter next) {
    if (_savedFilter == next) return;
    setState(() => _savedFilter = next);
  }

  String _computeRatioAndMp(int w, int h) =>
      ResolutionMath.formatAspectAndMp(w, h);

  bool get _isCurrentFavorite => widget.favoriteResolutions.any(
    (e) => e.width == widget.width && e.height == widget.height,
  );

  double _measureSingleLineWidth(
    BuildContext context,
    String text,
    TextStyle style,
  ) {
    final effectiveStyle = DefaultTextStyle.of(context).style.merge(style);
    final painter = TextPainter(
      text: TextSpan(text: text, style: effectiveStyle),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final isFav = _isCurrentFavorite;
    final titleStyle = TextStyle(
      fontSize: 13.5,
      fontWeight: FontWeight.w700,
      color: colors.textPrimary,
    );
    final costBadgeLabel = widget.isOpusFree
        ? l10n.opusFree
        : l10n.inpaintPointsShort;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. 顶栏：标题 + Opus 免费/需点数徽章 + 右侧紧凑 [手写板 | 比例像素] 模式切换
        // 空间收窄时优先隐藏 Opus 徽章，保证「分辨率」标题完整显示
        Row(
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
        ),
        const SizedBox(height: AppSpacing.sm),

        // 2. 官方预设下拉 + 集成式无框方向分段按钮
        ValueListenableBuilder<({int width, int height, bool isDragging})>(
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
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: colors.mutedBackground,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: context.flatFallbackBorder,
                    boxShadow: context.shadowControl,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildOrientationButton(
                        icon: Icons.crop_landscape_rounded,
                        tooltip: l10n.resolutionOrientationLandscape,
                        isSelected:
                            orientation == ResolutionOrientation.landscape,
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
                        isSelected:
                            orientation == ResolutionOrientation.portrait,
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
                                final cat =
                                    category == ResolutionCategory.custom
                                    ? ResolutionCategory.normal
                                    : category;
                                final (
                                  w,
                                  h,
                                ) = ResolutionPresetHelper.getDimensions(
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
        ),
        const SizedBox(height: AppSpacing.sm),

        // 3. 统一浅底尺寸条 (W / ⇄ / H) + 右侧独立等高收藏键
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
                decoration: BoxDecoration(
                  color: colors.mutedBackground,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: context.flatFallbackBorder,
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
                        variant: AppIconButtonVariant.elevated,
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  backgroundColor: isFav
                      ? colors.primaryTint
                      : colors.mutedBackground,
                  hoverColor: isFav
                      ? colors.primaryTint
                      : context.mutedHoverColor,
                  borderColor: context.flatFallbackBorderColor,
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
                          isFav
                              ? Icons.star_rounded
                              : Icons.star_outline_rounded,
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
                            fontWeight: isFav
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: isFav
                                ? colors.primary
                                : colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }(),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.xs),

        // 比例与像素总量极简等宽摘要（仅局部监听预览尺寸，零整行 rebuild）
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child:
                ValueListenableBuilder<
                  ({int width, int height, bool isDragging})
                >(
                  valueListenable: _previewNotifier,
                  builder: (context, preview, _) {
                    final label = _computeRatioAndMp(
                      preview.width,
                      preview.height,
                    );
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
        ),
        const SizedBox(height: AppSpacing.sm),

        // 4. 模式视图 (手写板 / 比例像素)
        if (_inputMode == _ResolutionInputMode.pad)
          AspectRatio(
            aspectRatio: 1.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.mutedBackground,
                borderRadius: BorderRadius.circular(AppRadius.lg),
                border: context.flatFallbackBorder,
                boxShadow: context.shadowSurface,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.lg),
                clipBehavior: Clip.antiAlias,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size = constraints.biggest;
                    const margin = 6.0;
                    final side = min(
                      size.width - margin * 2,
                      size.height - margin * 2,
                    );
                    final origin = Offset(
                      (size.width - side) / 2,
                      size.height - (size.height - side) / 2,
                    );

                    return AppPanGestureRegion(
                      key: const ValueKey('resolution_pan_surface'),
                      onTapUp: (details) {
                        final pos = details.localPosition;
                        final handles = _getHandles(origin, side);
                        if (_hit(pos, handles.corner, 18) ||
                            _hit(pos, handles.top, 16) ||
                            _hit(pos, handles.right, 16)) {
                          return;
                        }
                        _handlePos(pos, origin, side, 'corner');
                      },
                      onPanDown: (details) {
                        final pos = details.localPosition;
                        final hd = _getHandles(origin, side);
                        if (_hit(pos, hd.corner, 18)) {
                          _dragMode = 'corner';
                          _previewNotifier.value = (
                            width: _width,
                            height: _height,
                            isDragging: true,
                          );
                        } else if (_hit(pos, hd.top, 16)) {
                          _dragMode = 'top';
                          _previewNotifier.value = (
                            width: _width,
                            height: _height,
                            isDragging: true,
                          );
                        } else if (_hit(pos, hd.right, 16)) {
                          _dragMode = 'right';
                          _previewNotifier.value = (
                            width: _width,
                            height: _height,
                            isDragging: true,
                          );
                        } else {
                          _dragMode = 'corner';
                          _handlePos(pos, origin, side, _dragMode!);
                        }
                      },
                      onPanUpdate: (details) {
                        if (_dragMode != null) {
                          _handlePos(
                            details.localPosition,
                            origin,
                            side,
                            _dragMode!,
                          );
                        }
                      },
                      onPanEnd: (_) => _finishDrag(),
                      onPanCancel: () => _finishDrag(cancelled: true),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // 静态背景点阵与坐标轴图层 (独立 RepaintBoundary，拖拽期间零重绘)
                          RepaintBoundary(
                            child: CustomPaint(
                              size: size,
                              isComplex: true,
                              painter: _ResolutionPadGridPainter(
                                padMax: _padMax,
                                origin: origin,
                                side: side,
                                colors: colors,
                              ),
                            ),
                          ),
                          // 动态前景选区、尺寸徽标与手柄图层 (由 ValueNotifier 驱动重绘，零 Widget rebuild)
                          RepaintBoundary(
                            child: CustomPaint(
                              size: size,
                              painter: _ResolutionPadSelectionPainter(
                                previewListenable: _previewNotifier,
                                padMax: _padMax,
                                origin: origin,
                                side: side,
                                colors: colors,
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          )
        else
          _buildRatioMpPanel(context),

        // 4. 收藏与近期使用记录条 (有记录时展示)
        _buildSavedResolutionsStrip(context),
      ],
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
          : colors.textMuted.withValues(alpha: 0.4),
    );
  }

  ({Offset corner, Offset top, Offset right}) _getHandles(
    Offset origin,
    double side,
  ) {
    final fx = (_width / _padMax).clamp(0.0, 1.0);
    final fy = (_height / _padMax).clamp(0.0, 1.0);

    final corner = Offset(origin.dx + fx * side, origin.dy - fy * side);
    final top = Offset(origin.dx + (fx * side) / 2, corner.dy);
    final right = Offset(corner.dx, origin.dy - (fy * side) / 2);
    return (corner: corner, top: top, right: right);
  }

  bool _hit(Offset pt, Offset target, double radius) {
    return (pt - target).distance <= radius;
  }

  void _handlePos(Offset pt, Offset origin, double side, String mode) {
    final fx = ((pt.dx - origin.dx) / side).clamp(0.0, 1.0);
    final fy = ((origin.dy - pt.dy) / side).clamp(0.0, 1.0);

    final targetW = ((fx * _padMax / _snap).round() * _snap).clamp(
      _snap,
      _padMax,
    );
    final targetH = ((fy * _padMax / _snap).round() * _snap).clamp(
      _snap,
      _padMax,
    );

    if (mode == 'top') {
      _applyDimensions(_width, targetH);
    } else if (mode == 'right') {
      _applyDimensions(targetW, _height);
    } else {
      _applyDimensions(targetW, targetH);
    }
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
              child: TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                textAlign: TextAlign.center,
                style: AppTheme.monoStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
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

/// 2D 可视化画布静态背景点阵与坐标轴绘制器 (独立 RepaintBoundary，拖拽期间零重绘)
class _ResolutionPadGridPainter extends CustomPainter {
  final int padMax;
  final Offset origin;
  final double side;
  final AppColorsExtension colors;

  const _ResolutionPadGridPainter({
    required this.padMax,
    required this.origin,
    required this.side,
    required this.colors,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. 批量绘制点阵 (Float32List + drawRawPoints 替代 1,089 次 drawCircle)
    final dotPaint = Paint()
      ..color = colors.textMuted.withValues(alpha: 0.45)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final gridStep = (64 / padMax) * side;
    final cols = (padMax / 64).round();
    final count = cols + 1;
    final rawPoints = Float32List(count * count * 2);
    var writeIdx = 0;
    for (int i = 0; i <= cols; i++) {
      final dx = origin.dx + i * gridStep;
      for (int j = 0; j <= cols; j++) {
        rawPoints[writeIdx++] = dx;
        rawPoints[writeIdx++] = origin.dy - j * gridStep;
      }
    }
    canvas.drawRawPoints(ui.PointMode.points, rawPoints, dotPaint);

    // 2. 绘制原点坐标基准线
    final axisPaint = Paint()
      ..color = colors.borderHover
      ..strokeWidth = 1.0;
    canvas.drawLine(origin, Offset(origin.dx + side, origin.dy), axisPaint);
    canvas.drawLine(origin, Offset(origin.dx, origin.dy - side), axisPaint);
  }

  @override
  bool shouldRepaint(covariant _ResolutionPadGridPainter oldDelegate) {
    return oldDelegate.padMax != padMax ||
        oldDelegate.origin != origin ||
        oldDelegate.side != side ||
        oldDelegate.colors != colors;
  }
}

/// 2D 可视化画布动态前景绘制器 (选区、尺寸徽标、交互手柄；由 ValueListenable 驱动重绘)
class _ResolutionPadSelectionPainter extends CustomPainter {
  final ValueListenable<({int width, int height, bool isDragging})>
  previewListenable;
  final int padMax;
  final Offset origin;
  final double side;
  final AppColorsExtension colors;

  _ResolutionPadSelectionPainter({
    required this.previewListenable,
    required this.padMax,
    required this.origin,
    required this.side,
    required this.colors,
  }) : super(repaint: previewListenable);

  @override
  void paint(Canvas canvas, Size size) {
    final dims = previewListenable.value;
    final width = dims.width;
    final height = dims.height;

    // 1. 计算当前尺寸矩形几何
    final fx = (width / padMax).clamp(0.0, 1.0);
    final fy = (height / padMax).clamp(0.0, 1.0);

    final rectW = fx * side;
    final rectH = fy * side;
    final rect = Rect.fromLTWH(origin.dx, origin.dy - rectH, rectW, rectH);

    // 2. 填充主色半透明选区
    final fillPaint = Paint()
      ..color = colors.primary.withValues(alpha: 0.16)
      ..style = PaintingStyle.fill;
    canvas.drawRect(rect, fillPaint);

    // 3. 绘制选区外边框 (主色)
    final borderPaint = Paint()
      ..color = colors.primary
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    canvas.drawRect(rect, borderPaint);

    // 4. 绘制选区尺寸徽标标签 (微白胶囊底色 + 主色等宽文字，严格释放 TextPainter 防止原生 Paragraph 泄漏)
    final textSpan = TextSpan(
      text: '$width × $height',
      style: TextStyle(
        color: colors.primary,
        fontSize: 10,
        fontWeight: FontWeight.w700,
        fontFamily: AppTheme.monoFontFamily,
        fontFamilyFallback: AppTheme.monoFontFamilyFallback,
      ),
    );
    final tp = TextPainter(text: textSpan, textDirection: TextDirection.ltr);
    try {
      tp.layout();
      final badgeRect = Rect.fromLTWH(
        (rect.right - tp.width - 8).clamp(
          origin.dx + 4,
          size.width - tp.width - 8,
        ),
        (rect.bottom - tp.height - 6).clamp(0.0, size.height - tp.height - 6),
        tp.width + 6,
        tp.height + 4,
      );
      final rBadge = RRect.fromRectAndRadius(
        badgeRect,
        const Radius.circular(AppRadius.xs),
      );
      canvas.drawRRect(
        rBadge,
        Paint()..color = colors.cardBackground.withValues(alpha: 0.92),
      );
      canvas.drawRRect(
        rBadge,
        Paint()
          ..color = colors.primary.withValues(alpha: 0.2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
      tp.paint(canvas, Offset(badgeRect.left + 3, badgeRect.top + 2));
    } finally {
      tp.dispose();
    }

    // 5. 绘制交互手柄 Handle
    // (1) 顶部高度手柄 (错误语义色，与宽度手柄主色形成区分)
    final topHandle = Offset(origin.dx + rectW / 2, rect.top);
    canvas.drawCircle(topHandle, 4.5, Paint()..color = colors.error);
    canvas.drawCircle(
      topHandle,
      4.5,
      Paint()
        ..color = colors.cardBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // (2) 右侧宽度手柄 (主色)
    final rightHandle = Offset(rect.right, origin.dy - rectH / 2);
    canvas.drawCircle(rightHandle, 4.5, Paint()..color = colors.primary);
    canvas.drawCircle(
      rightHandle,
      4.5,
      Paint()
        ..color = colors.cardBackground
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    // (3) 右上角双向手柄 (卡片底色填充 + 主色描边环)
    final cornerHandle = Offset(rect.right, rect.top);
    // 投影
    canvas.drawCircle(
      cornerHandle.translate(0, 0.8),
      6.0,
      Paint()..color = AppChromeColors.black.withValues(alpha: 0.15),
    );
    canvas.drawCircle(
      cornerHandle,
      6.0,
      Paint()..color = colors.cardBackground,
    );
    canvas.drawCircle(
      cornerHandle,
      6.0,
      Paint()
        ..color = colors.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0,
    );
  }

  @override
  bool shouldRepaint(covariant _ResolutionPadSelectionPainter oldDelegate) {
    return oldDelegate.previewListenable != previewListenable ||
        oldDelegate.padMax != padMax ||
        oldDelegate.origin != origin ||
        oldDelegate.side != side ||
        oldDelegate.colors != colors;
  }
}
