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
import 'package:novelai_harness/ui/core/widgets/app_icon_label.dart';
import 'package:novelai_harness/ui/core/widgets/app_number_slider.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_prompt_dialog.dart';
import 'package:novelai_harness/ui/core/widgets/app_segmented_controls.dart';
import 'package:novelai_harness/ui/core/widgets/app_surface_containers.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_pressable.dart';
import 'package:novelai_harness/ui/core/widgets/app_tactile_surface.dart';
import 'package:novelai_harness/ui/core/widgets/app_text_fields.dart';
import 'package:novelai_harness/ui/core/widgets/app_toast.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

part 'resolution_pad_canvas.dart';
part 'resolution_pad_controls.dart';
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
  ) => AppIconLabel.measureMaxTextWidth(context, labels: [text], style: style);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeaderBar(context),
        const SizedBox(height: AppSpacing.sm),
        _buildPresetAndOrientationRow(context),
        const SizedBox(height: AppSpacing.sm),
        _buildDimensionInputRow(context),
        const SizedBox(height: AppSpacing.xs),
        _buildRatioAndMpSummary(context),
        const SizedBox(height: AppSpacing.sm),
        if (_inputMode == _ResolutionInputMode.pad)
          _buildPadCanvas(context)
        else
          _buildRatioMpPanel(context),
        _buildSavedResolutionsStrip(context),
      ],
    );
  }
}
