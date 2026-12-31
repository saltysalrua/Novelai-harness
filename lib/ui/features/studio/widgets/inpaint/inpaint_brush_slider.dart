import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_floating_dock.dart';

/// 笔刷尺寸胶囊（桌面 + 手机共用，通过 ValueListenable 隔离拖动期间的像素读数更新）
class InpaintBrushSizePill extends StatelessWidget {
  final bool isEraser;
  final double brushRadius;
  final double minRadius;
  final double maxRadius;
  final int minSide;
  final bool glass;
  final bool embedded;
  final ValueListenable<double?> previewListenable;
  final ValueChanged<double?> onPreviewChanged;
  final ValueChanged<double> onCommit;

  const InpaintBrushSizePill({
    super.key,
    required this.isEraser,
    required this.brushRadius,
    required this.minRadius,
    required this.maxRadius,
    required this.minSide,
    required this.glass,
    this.embedded = false,
    required this.previewListenable,
    required this.onPreviewChanged,
    required this.onCommit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final row = Row(
      key: embedded ? const ValueKey('inpaint-brush-size-dock') : null,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          isEraser ? Icons.layers_clear_rounded : Icons.circle,
          size: isEraser ? 12 : 9,
          color: isEraser ? colors.textSecondary : colors.coral,
        ),
        const SizedBox(width: AppSpacing.xs),
        InpaintBrushSizeSlider(
          value: brushRadius,
          min: minRadius,
          max: maxRadius,
          onPreviewChanged: onPreviewChanged,
          onCommit: onCommit,
        ),
        const SizedBox(width: AppSpacing.xs),
        ValueListenableBuilder<double?>(
          valueListenable: previewListenable,
          builder: (context, preview, _) {
            final r = preview ?? brushRadius;
            final px = (r * minSide * 2).round();
            return SizedBox(
              width: 34,
              child: Text(
                '${px}px',
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: colors.textSecondary,
                ),
              ),
            );
          },
        ),
      ],
    );
    if (embedded) return row;
    return AppFloatingDock(
      key: const ValueKey('inpaint-brush-size-dock'),
      surface: glass
          ? AppFloatingDockSurface.glassPill
          : AppFloatingDockSurface.card,
      radius: AppRadius.pill,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smMd,
        vertical: AppSpacing.xxs,
      ),
      child: row,
    );
  }
}

/// 本地拖动、松手提交的非线性笔刷大小滑条 (平方映射：小笔刷区间更细腻，
/// 拖动期间零 notifyListeners，同时通过回调驱动画布中心圆环实时预览)
class InpaintBrushSizeSlider extends StatefulWidget {
  final double value;
  final double min;
  final double max;
  final ValueChanged<double?> onPreviewChanged;
  final ValueChanged<double> onCommit;

  const InpaintBrushSizeSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onPreviewChanged,
    required this.onCommit,
  });

  @override
  State<InpaintBrushSizeSlider> createState() => _InpaintBrushSizeSliderState();
}

class _InpaintBrushSizeSliderState extends State<InpaintBrushSizeSlider> {
  double? _dragNormalized;
  int? _lastHapticStep;

  double _toSlider(double radius) {
    final norm = ((radius - widget.min) / (widget.max - widget.min)).clamp(
      0.0,
      1.0,
    );
    return math.sqrt(norm);
  }

  double _fromSlider(double t) {
    final clamped = t.clamp(0.0, 1.0);
    return widget.min + clamped * clamped * (widget.max - widget.min);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sliderValue =
        _dragNormalized ??
        _toSlider(widget.value.clamp(widget.min, widget.max));
    return SizedBox(
      width: 92,
      height: 28,
      child: SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 4,
          activeTrackColor: colors.primary,
          inactiveTrackColor: colors.mutedBackground,
          thumbColor: AppChromeColors.white,
          overlayColor: colors.primary.withValues(alpha: AppOpacity.tintMedium),
          thumbShape: const RoundSliderThumbShape(
            enabledThumbRadius: 8,
            elevation: 2,
          ),
          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
        ),
        child: Slider(
          value: sliderValue,
          min: 0.0,
          max: 1.0,
          onChanged: (t) {
            final step = (t * 24).round();
            if (_lastHapticStep != step) {
              _lastHapticStep = step;
              AppHaptics.selection();
            }
            setState(() => _dragNormalized = t);
            widget.onPreviewChanged(_fromSlider(t));
          },
          onChangeEnd: (t) {
            _lastHapticStep = null;
            AppHaptics.light();
            final radius = _fromSlider(t);
            setState(() => _dragNormalized = null);
            widget.onCommit(radius);
          },
        ),
      ),
    );
  }
}
