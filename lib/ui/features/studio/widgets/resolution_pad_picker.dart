import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:novelai_harness/data/models/novelai_models.dart';
import 'package:novelai_harness/ui/core/context_l10n.dart';
import 'package:novelai_harness/ui/core/theme/app_colors_extension.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_badge.dart';
import 'package:novelai_harness/ui/core/widgets/app_dropdown.dart';
import 'package:novelai_harness/ui/core/widgets/app_icon_button.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';
import 'package:novelai_harness/ui/core/widgets/app_pan_gesture_region.dart';
import 'package:novelai_harness/ui/core/widgets/app_transitions.dart';

/// Notion 浅色风格与 2D 可视化交互手写板相结合的分辨率选择器
class ResolutionPadPicker extends StatefulWidget {
  final int width;
  final int height;
  final bool isOpusFree;
  final ValueChanged<({int width, int height})> onChanged;

  const ResolutionPadPicker({
    super.key,
    required this.width,
    required this.height,
    this.isOpusFree = false,
    required this.onChanged,
  });

  @override
  State<ResolutionPadPicker> createState() => _ResolutionPadPickerState();
}

class _ResolutionPadPickerState extends State<ResolutionPadPicker> {
  static const int _snap = 64;
  static const int _padMax = 2048;

  String? _dragMode; // 'corner', 'top', 'right', 'both'
  bool _hasDragPreview = false;

  late final ValueNotifier<({int width, int height, bool isDragging})>
  _previewNotifier;

  int get _width => _previewNotifier.value.width;
  int get _height => _previewNotifier.value.height;

  late TextEditingController _widthController;
  late TextEditingController _heightController;
  final FocusNode _widthFocusNode = FocusNode();
  final FocusNode _heightFocusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _previewNotifier = ValueNotifier((
      width: widget.width,
      height: widget.height,
      isDragging: false,
    ));
    _widthController = TextEditingController(text: '${widget.width}');
    _heightController = TextEditingController(text: '${widget.height}');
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
    _widthFocusNode.dispose();
    _heightFocusNode.dispose();
    super.dispose();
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

  String _computeRatioAndMp(int w, int h) {
    final mp = (w * h) / 1000000.0;

    int gcd(int a, int b) => b == 0 ? a : gcd(b, a % b);
    final g = gcd(w, h);
    final ratioW = (w / g).round();
    final ratioH = (h / g).round();

    String ratioText = '$ratioW:$ratioH';
    if ((ratioW == 13 && ratioH == 19) || (w == 832 && h == 1216)) {
      ratioText = '13:19';
    } else if (ratioW == 19 && ratioH == 13 || (w == 1216 && h == 832)) {
      ratioText = '19:13';
    } else if (ratioW == 17 && ratioH == 30) {
      ratioText = '9:16';
    }

    return '$ratioText · ${mp.toStringAsFixed(2)}MP';
  }

  void _handlePadTapUp(TapUpDetails details, Offset origin, double side) {
    final pos = details.localPosition;
    final handles = _getHandles(origin, side);
    if (_hit(pos, handles.corner, 18) ||
        _hit(pos, handles.top, 16) ||
        _hit(pos, handles.right, 16)) {
      return;
    }
    _handlePos(pos, origin, side, 'corner');
  }

  void _handlePadPanDown(DragDownDetails details, Offset origin, double side) {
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
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              l10n.resolutionTitle,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            if (widget.isOpusFree)
              AppBadge(
                label: l10n.opusFree,
                variant: AppBadgeVariant.success,
                fontSize: 10,
              ),
          ],
        ),
        const SizedBox(height: 8),
        _ResolutionPresetBar(
          previewNotifier: _previewNotifier,
          onApplyDimensions: _applyDimensions,
          onSwapDimensions: _swapDimensions,
        ),
        const SizedBox(height: 8),
        _ResolutionDimensionRow(
          widthController: _widthController,
          heightController: _heightController,
          widthFocusNode: _widthFocusNode,
          heightFocusNode: _heightFocusNode,
          previewNotifier: _previewNotifier,
          computeRatioAndMp: _computeRatioAndMp,
          onSubmitWidth: (val) => _applyDimensions(
            int.tryParse(val) ?? widget.width,
            widget.height,
          ),
          onSubmitHeight: (val) => _applyDimensions(
            widget.width,
            int.tryParse(val) ?? widget.height,
          ),
        ),
        const SizedBox(height: 10),
        _ResolutionInteractivePad(
          previewNotifier: _previewNotifier,
          padMax: _padMax,
          onTapUp: _handlePadTapUp,
          onPanDown: _handlePadPanDown,
          onPanUpdate: (details, origin, side) {
            if (_dragMode != null) {
              _handlePos(details.localPosition, origin, side, _dragMode!);
            }
          },
          onPanEnd: (_) => _finishDrag(),
          onPanCancel: () => _finishDrag(cancelled: true),
        ),
      ],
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

class _ResolutionPresetBar extends StatelessWidget {
  final ValueListenable<({int width, int height, bool isDragging})>
  previewNotifier;
  final void Function(int width, int height) onApplyDimensions;
  final VoidCallback onSwapDimensions;

  const _ResolutionPresetBar({
    required this.previewNotifier,
    required this.onApplyDimensions,
    required this.onSwapDimensions,
  });

  void _selectOrientation(
    ResolutionCategory category,
    ResolutionOrientation orientation,
  ) {
    final cat = category == ResolutionCategory.custom
        ? ResolutionCategory.normal
        : category;
    final (w, h) = ResolutionPresetHelper.getDimensions(cat, orientation);
    onApplyDimensions(w, h);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ValueListenableBuilder<({int width, int height, bool isDragging})>(
      valueListenable: previewNotifier,
      builder: (context, preview, _) {
        final category = ResolutionCategory.fromDimensions(
          preview.width,
          preview.height,
        );
        final orientation = ResolutionOrientation.fromDimensions(
          preview.width,
          preview.height,
        );
        final supportsSquare = ResolutionPresetHelper.supportsSquare(category);
        return Row(
          children: [
            Expanded(
              child: AppDropdown<ResolutionCategory>.simple(
                value: category,
                items: ResolutionCategory.values,
                labelOf: (cat) => cat.label,
                iconOf: (cat) => Icons.aspect_ratio_rounded,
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
                    onApplyDimensions(w, h);
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            _OrientationToggleButton(
              icon: Icons.crop_landscape_rounded,
              tooltip: l10n.resolutionOrientationLandscape,
              isSelected: orientation == ResolutionOrientation.landscape,
              onTap: () =>
                  _selectOrientation(category, ResolutionOrientation.landscape),
            ),
            const SizedBox(width: 4),
            _OrientationToggleButton(
              icon: Icons.crop_portrait_rounded,
              tooltip: l10n.resolutionOrientationPortrait,
              isSelected: orientation == ResolutionOrientation.portrait,
              onTap: () =>
                  _selectOrientation(category, ResolutionOrientation.portrait),
            ),
            const SizedBox(width: 4),
            _OrientationToggleButton(
              icon: Icons.crop_square_rounded,
              tooltip: supportsSquare
                  ? l10n.resolutionOrientationSquare
                  : l10n.resolutionOrientationSquareDisabled,
              isSelected: orientation == ResolutionOrientation.square,
              onTap: supportsSquare
                  ? () => _selectOrientation(
                      category,
                      ResolutionOrientation.square,
                    )
                  : null,
            ),
            const SizedBox(width: 4),
            AppIconButton(
              icon: Icons.swap_horiz_rounded,
              tooltip: l10n.resolutionSwapTooltip,
              size: 38,
              iconSize: 18,
              onPressed: onSwapDimensions,
            ),
          ],
        );
      },
    );
  }
}

class _OrientationToggleButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool isSelected;
  final VoidCallback? onTap;

  const _OrientationToggleButton({
    required this.icon,
    required this.tooltip,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isEnabled = onTap != null;
    return AppIconButton(
      icon: icon,
      tooltip: tooltip,
      size: 38,
      iconSize: 18,
      enabled: isEnabled,
      onPressed: onTap,
      backgroundColor: isEnabled && isSelected ? colors.primaryTint : null,
      borderColor: isEnabled && isSelected ? colors.primary : null,
      iconColor: isEnabled
          ? (isSelected ? colors.primary : colors.textSecondary)
          : null,
    );
  }
}

class _ResolutionDimensionRow extends StatelessWidget {
  final TextEditingController widthController;
  final TextEditingController heightController;
  final FocusNode widthFocusNode;
  final FocusNode heightFocusNode;
  final ValueListenable<({int width, int height, bool isDragging})>
  previewNotifier;
  final String Function(int width, int height) computeRatioAndMp;
  final ValueChanged<String> onSubmitWidth;
  final ValueChanged<String> onSubmitHeight;

  const _ResolutionDimensionRow({
    required this.widthController,
    required this.heightController,
    required this.widthFocusNode,
    required this.heightFocusNode,
    required this.previewNotifier,
    required this.computeRatioAndMp,
    required this.onSubmitWidth,
    required this.onSubmitHeight,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        Expanded(
          child: _DimensionInputField(
            prefix: 'W',
            controller: widthController,
            focusNode: widthFocusNode,
            onSubmitted: onSubmitWidth,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            '×',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: colors.textSecondary,
            ),
          ),
        ),
        Expanded(
          child: _DimensionInputField(
            prefix: 'H',
            controller: heightController,
            focusNode: heightFocusNode,
            onSubmitted: onSubmitHeight,
          ),
        ),
        const SizedBox(width: 6),
        AnimatedContainer(
          duration: AppMotion.resolveDuration(
            context,
            AppMotionDurations.quick,
          ),
          curve: AppMotionCurves.smoothOut,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.mutedBackground,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: colors.borderDefault),
          ),
          child:
              ValueListenableBuilder<
                ({int width, int height, bool isDragging})
              >(
                valueListenable: previewNotifier,
                builder: (context, preview, _) {
                  final label = computeRatioAndMp(
                    preview.width,
                    preview.height,
                  );
                  final style = TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                    fontFamily: 'monospace',
                  );
                  if (preview.isDragging) return Text(label, style: style);
                  return AppTextSwap(
                    text: label,
                    enableBlur: false,
                    alignment: Alignment.center,
                    style: style,
                  );
                },
              ),
        ),
      ],
    );
  }
}

class _ResolutionInteractivePad extends StatelessWidget {
  final ValueListenable<({int width, int height, bool isDragging})>
  previewNotifier;
  final int padMax;
  final void Function(TapUpDetails details, Offset origin, double side) onTapUp;
  final void Function(DragDownDetails details, Offset origin, double side)
  onPanDown;
  final void Function(DragUpdateDetails details, Offset origin, double side)
  onPanUpdate;
  final GestureDragEndCallback onPanEnd;
  final VoidCallback onPanCancel;

  const _ResolutionInteractivePad({
    required this.previewNotifier,
    required this.padMax,
    required this.onTapUp,
    required this.onPanDown,
    required this.onPanUpdate,
    required this.onPanEnd,
    required this.onPanCancel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AspectRatio(
      aspectRatio: 1.0,
      child: Container(
        decoration: BoxDecoration(
          color: colors.mutedBackground,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          border: Border.all(color: colors.borderDefault),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = constraints.biggest;
            const margin = 6.0;
            final side = min(size.width - margin * 2, size.height - margin * 2);
            final origin = Offset(
              (size.width - side) / 2,
              size.height - (size.height - side) / 2,
            );
            return AppPanGestureRegion(
              key: const ValueKey('resolution_pan_surface'),
              onTapUp: (d) => onTapUp(d, origin, side),
              onPanDown: (d) => onPanDown(d, origin, side),
              onPanUpdate: (d) => onPanUpdate(d, origin, side),
              onPanEnd: onPanEnd,
              onPanCancel: onPanCancel,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      size: size,
                      isComplex: true,
                      painter: _ResolutionPadGridPainter(
                        padMax: padMax,
                        origin: origin,
                        side: side,
                        colors: colors,
                      ),
                    ),
                  ),
                  RepaintBoundary(
                    child: CustomPaint(
                      size: size,
                      painter: _ResolutionPadSelectionPainter(
                        previewListenable: previewNotifier,
                        padMax: padMax,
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

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppNumericInputFrame(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      isFocused: _isFocused,
      child: Row(
        children: [
          Text(
            widget.prefix,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Focus(
              onFocusChange: (hasFocus) {
                if (_isFocused != hasFocus) {
                  setState(() => _isFocused = hasFocus);
                }
                if (!hasFocus) {
                  widget.onSubmitted(widget.controller.text);
                }
              },
              child: TextField(
                controller: widget.controller,
                focusNode: widget.focusNode,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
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
                onSubmitted: widget.onSubmitted,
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
        fontFamily: 'monospace',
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
      Paint()..color = Colors.black.withValues(alpha: 0.15),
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
