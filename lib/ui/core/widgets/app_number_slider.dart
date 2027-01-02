import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';
import 'package:novelai_harness/ui/core/widgets/app_numeric_input_frame.dart';

/// 统一双向绑定微调数值滑块组件
///
/// 左侧数字输入框 + 右侧连续滑块，支持整型与浮点型，
/// 具备自动范围钳制、步长吸附与单位后缀支持。
///
/// 输入框同时支持回车提交与**失焦自动提交**（点击别处不丢输入）；
/// 滑块手柄规格 (radius 8 + 白色浮起)；
/// 滑块始终以连续模式运行（不传 Material `divisions`），由内部按 `step` 实时吸附，
/// 避免 Flutter 离散滑块自带的 100ms 追赶缓动动画导致拖动粘滞不跟手。
class AppNumberSlider extends StatefulWidget {
  /// 标题；传 null 时隐藏标题行 (嵌入 AppSettingTile.bottomChild 等容器内使用)
  final String? title;
  final double value;
  final double min;
  final double max;
  final int fractionDigits;
  final double? step;
  final String? unit;

  /// 输入提交或滑块手势结束时回调；拖动预览仅更新组件内部状态。
  final ValueChanged<double> onChanged;

  /// 滑块拖动过程中的实时预览回调（不替代松手提交 [onChanged]，用于驱动局部 ValueNotifier 预览）。
  final ValueChanged<double>? onPreviewChanged;

  /// 为 false 时锁定输入和滑块，用于算力档位强制参数。
  final bool enabled;

  /// 是否允许在输入框中键入负数 (滑块仍限制在 [min, max] 视觉范围内)
  final bool allowNegativeInput;

  /// 是否允许在输入框中键入超出 [max] 的数值 (对齐官网 uncap 特性)
  final bool uncapInput;

  const AppNumberSlider({
    super.key,
    this.title,
    required this.value,
    required this.min,
    required this.max,
    this.fractionDigits = 0,
    this.step,
    this.unit,
    this.enabled = true,
    this.allowNegativeInput = false,
    this.uncapInput = false,
    required this.onChanged,
    this.onPreviewChanged,
  });

  /// 整型滑块便捷工厂
  factory AppNumberSlider.integer({
    Key? key,
    String? title,
    required int value,
    required int min,
    required int max,
    int step = 1,
    String? unit,
    bool enabled = true,
    required ValueChanged<int> onChanged,
  }) {
    return AppNumberSlider(
      key: key,
      title: title,
      value: value.toDouble(),
      min: min.toDouble(),
      max: max.toDouble(),
      fractionDigits: 0,
      step: step.toDouble(),
      unit: unit,
      enabled: enabled,
      onChanged: (v) => onChanged(v.round()),
    );
  }

  @override
  State<AppNumberSlider> createState() => _AppNumberSliderState();
}

class _AppNumberSliderState extends State<AppNumberSlider> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  double? _dragValue;
  bool _isFocused = false;

  String _format(double v) => v.toStringAsFixed(widget.fractionDigits);

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _format(widget.value));
    _focusNode = FocusNode();
    // 失焦自动提交：鼠标点击别处不再丢失输入框内容
    _focusNode.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    if (!mounted) return;
    final hasFocus = _focusNode.hasFocus;
    if (_isFocused != hasFocus) {
      setState(() => _isFocused = hasFocus);
    }
    if (!hasFocus) {
      _submit(_controller.text);
    }
  }

  @override
  void didUpdateWidget(AppNumberSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    final disabled = oldWidget.enabled && !widget.enabled;
    if (disabled ||
        oldWidget.value != widget.value ||
        oldWidget.min != widget.min ||
        oldWidget.max != widget.max) {
      // 外部更新或禁用切换优先，避免迟到的拖动提交覆盖模型切换、Agent 修改或残留预览值。
      _dragValue = null;
      final parsed = double.tryParse(_controller.text);
      if (disabled || parsed != widget.value) {
        _controller.text = _format(widget.value);
      }
    }
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 将原始值吸附到步长网格 (优先对齐 step 的自然整数倍，避免 min=0.01、
  /// step=0.05 时整条网格偏移 0.01 产生 0.06 / 0.11 / ... / 0.96 且滑不到 max)
  double _snapToStep(double v) {
    final step = widget.step;
    if (step == null || step <= 0) return v;
    if (v <= widget.min) return widget.min;
    if (v >= widget.max) return widget.max;
    final snapped = (v / step).round() * step;
    return snapped.clamp(widget.min, widget.max).toDouble();
  }

  void _submit(String val) {
    if (!widget.enabled) {
      _controller.text = _format(widget.value);
      return;
    }
    final parsed = double.tryParse(val.trim());
    if (parsed != null && parsed.isFinite) {
      double resolved;
      if (widget.allowNegativeInput || widget.uncapInput) {
        final lower = widget.allowNegativeInput ? -99.0 : widget.min;
        final upper = widget.uncapInput ? 99.0 : widget.max;
        resolved = parsed.clamp(lower, upper).toDouble();
      } else {
        resolved = _snapToStep(parsed).clamp(widget.min, widget.max).toDouble();
      }
      final clamped = double.parse(
        resolved.toStringAsFixed(widget.fractionDigits),
      );
      _controller.text = _format(clamped);
      if (clamped != widget.value) widget.onChanged(clamped);
    } else {
      _controller.text = _format(widget.value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final sliderValue = _snapToStep(_dragValue ?? widget.value)
        .clamp(widget.min, widget.max)
        .toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.title != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title!,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: widget.enabled
                        ? colors.textPrimary
                        : colors.textMuted,
                  ),
                ),
              ),
              if (widget.unit != null)
                Text(
                  widget.unit!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textMuted,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        Row(
          children: [
            // 左侧单层平整微调输入框
            AppNumericInputFrame(
              width: 64,
              height: 36,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
              enabled: widget.enabled,
              isFocused: _isFocused,
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                readOnly: !widget.enabled,
                enabled: widget.enabled,
                keyboardType: TextInputType.numberWithOptions(
                  decimal: widget.fractionDigits > 0,
                  signed: widget.min < 0 || widget.allowNegativeInput,
                ),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: widget.enabled ? colors.textPrimary : colors.textMuted,
                ),
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  isDense: true,
                  filled: false,
                ),
                onSubmitted: (v) {
                  _submit(v);
                  // 提交后释放焦点，让全局快捷键恢复生效
                  _focusNode.unfocus();
                },
              ),
            ),
            const SizedBox(width: AppSpacing.md),

            // 右侧连续滑块 (手柄 radius 8 + 白色浮起)
            // macOS 下绕开 Flutter 3.47 Material Slider 无条件挂载 OverlayPortal
            // 触发的孤立语义节点问题 (Flutter #182444)，保持视觉、交互与无障碍等价。
            Expanded(
              child: !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS
                  ? _MacOsTrackSlider(
                      value: sliderValue,
                      min: widget.min,
                      max: widget.max,
                      step: widget.step,
                      enabled: widget.enabled,
                      formattedValue: _format(sliderValue),
                      formatValue: _format,
                      activeColor: colors.primary,
                      inactiveColor: colors.mutedBackground,
                      overlayColor: colors.primary.withValues(
                        alpha: AppOpacity.tintMedium,
                      ),
                      focusColor: colors.borderFocus,
                      onChanged: (v) {
                        final snapped = _snapToStep(v);
                        final rounded = double.parse(
                          snapped.toStringAsFixed(widget.fractionDigits),
                        );
                        if (_dragValue == rounded) return;
                        AppHaptics.selection();
                        setState(() => _dragValue = rounded);
                        _controller.text = _format(rounded);
                        widget.onPreviewChanged?.call(rounded);
                      },
                      onChangeEnd: () {
                        final committed = _dragValue;
                        if (committed == null) return;
                        AppHaptics.light();
                        if (committed != widget.value) {
                          widget.onChanged(committed);
                          SchedulerBinding.instance.addPostFrameCallback((_) {
                            if (!mounted || _dragValue != committed) return;
                            setState(() => _dragValue = null);
                            _controller.text = _format(widget.value);
                          });
                        } else {
                          setState(() => _dragValue = null);
                        }
                      },
                    )
                  : SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: colors.primary,
                        inactiveTrackColor: colors.mutedBackground,
                        thumbColor: AppChromeColors.white,
                        overlayColor: colors.primary.withValues(
                          alpha: AppOpacity.tintMedium,
                        ),
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 8,
                          elevation: 2,
                        ),
                      ),
                      child: Slider(
                        value: sliderValue,
                        min: widget.min,
                        max: widget.max,
                        onChanged: widget.enabled
                            ? (v) {
                                final snapped = _snapToStep(v);
                                final rounded = double.parse(
                                  snapped.toStringAsFixed(
                                    widget.fractionDigits,
                                  ),
                                );
                                if (_dragValue == rounded) return;
                                AppHaptics.selection();
                                setState(() => _dragValue = rounded);
                                _controller.text = _format(rounded);
                                widget.onPreviewChanged?.call(rounded);
                              }
                            : null,
                        onChangeEnd: widget.enabled
                            ? (_) {
                                final committed = _dragValue;
                                if (committed == null) return;
                                AppHaptics.light();
                                if (committed != widget.value) {
                                  widget.onChanged(committed);
                                  // 延后至帧末清理：若父级同步回传新 value，didUpdateWidget 会无缝清掉 _dragValue；
                                  // 若父级拒绝变更，则在帧末自动回正到真实 widget.value，避免松手瞬间闪回旧值。
                                  SchedulerBinding.instance
                                      .addPostFrameCallback((_) {
                                        if (!mounted ||
                                            _dragValue != committed) {
                                          return;
                                        }
                                        setState(() => _dragValue = null);
                                        _controller.text = _format(
                                          widget.value,
                                        );
                                      });
                                } else {
                                  setState(() => _dragValue = null);
                                }
                              }
                            : null,
                      ),
                    ),
            ),
          ],
        ),
      ],
    );
  }
}

/// 零 [OverlayPortal] 的 macOS 轻量连续滑块：复刻 4px 轨道与 8px 白色浮起手柄，
/// 避免 Material [Slider] 内部的常驻 ValueIndicator [OverlayPortal] 在推送路由时
/// 向 macOS AccessibilityBridge 发送孤立语义节点 (Flutter #182444)。
class _MacOsTrackSlider extends StatefulWidget {
  const _MacOsTrackSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.enabled,
    required this.formattedValue,
    required this.formatValue,
    required this.activeColor,
    required this.inactiveColor,
    required this.overlayColor,
    required this.focusColor,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double value;
  final double min;
  final double max;
  final double? step;
  final bool enabled;
  final String formattedValue;
  final String Function(double) formatValue;
  final Color activeColor;
  final Color inactiveColor;
  final Color overlayColor;
  final Color focusColor;
  final ValueChanged<double> onChanged;
  final VoidCallback onChangeEnd;

  @override
  State<_MacOsTrackSlider> createState() => _MacOsTrackSliderState();
}

class _MacOsTrackSliderState extends State<_MacOsTrackSlider> {
  static const double _thumbRadius = 8.0;
  static const double _overlayRadius = 16.0;
  static const double _trackHeight = 4.0;

  bool _hovered = false;
  bool _dragging = false;
  bool _focused = false;

  @override
  void didUpdateWidget(covariant _MacOsTrackSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled && !widget.enabled) {
      _hovered = false;
      _dragging = false;
      _focused = false;
    }
  }

  double get _delta => widget.step != null && widget.step! > 0
      ? widget.step!
      : ((widget.max - widget.min) / 20.0);

  double _valueForLocalX(double dx, double width) {
    final trackSpan = (width - _overlayRadius * 2).clamp(1.0, double.infinity);
    final fraction = ((dx - _overlayRadius) / trackSpan).clamp(0.0, 1.0);
    return widget.min + (widget.max - widget.min) * fraction;
  }

  void _stepBy(double delta) {
    if (!widget.enabled) return;
    final next = (widget.value + delta).clamp(widget.min, widget.max);
    widget.onChanged(next);
    widget.onChangeEnd();
  }

  @override
  Widget build(BuildContext context) {
    final span = (widget.max - widget.min).abs();
    final fraction = span > 0
        ? ((widget.value - widget.min) / span).clamp(0.0, 1.0)
        : 0.0;

    final increased = (widget.value + _delta).clamp(widget.min, widget.max);
    final decreased = (widget.value - _delta).clamp(widget.min, widget.max);

    return Semantics(
      slider: true,
      enabled: widget.enabled,
      value: widget.formattedValue,
      increasedValue: widget.formatValue(increased),
      decreasedValue: widget.formatValue(decreased),
      onIncrease: widget.enabled ? () => _stepBy(_delta) : null,
      onDecrease: widget.enabled ? () => _stepBy(-_delta) : null,
      child: Focus(
        canRequestFocus: widget.enabled,
        onFocusChange: (focused) {
          final next = focused && widget.enabled;
          if (_focused != next) {
            setState(() => _focused = next);
          }
        },
        onKeyEvent: (_, event) {
          if (!widget.enabled ||
              (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
            return KeyEventResult.ignored;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowRight ||
              event.logicalKey == LogicalKeyboardKey.arrowUp) {
            _stepBy(_delta);
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft ||
              event.logicalKey == LogicalKeyboardKey.arrowDown) {
            _stepBy(-_delta);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: widget.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) {
            if (!_hovered) setState(() => _hovered = true);
          },
          onExit: (_) {
            if (_hovered) setState(() => _hovered = false);
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 160.0;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: widget.enabled
                    ? (d) {
                        widget.onChanged(
                          _valueForLocalX(d.localPosition.dx, width),
                        );
                        widget.onChangeEnd();
                      }
                    : null,
                onHorizontalDragStart: widget.enabled
                    ? (d) {
                        setState(() => _dragging = true);
                        widget.onChanged(
                          _valueForLocalX(d.localPosition.dx, width),
                        );
                      }
                    : null,
                onHorizontalDragUpdate: widget.enabled
                    ? (d) => widget.onChanged(
                        _valueForLocalX(d.localPosition.dx, width),
                      )
                    : null,
                onHorizontalDragEnd: widget.enabled
                    ? (_) {
                        setState(() => _dragging = false);
                        widget.onChangeEnd();
                      }
                    : null,
                onHorizontalDragCancel: widget.enabled
                    ? () {
                        setState(() => _dragging = false);
                        widget.onChangeEnd();
                      }
                    : null,
                child: SizedBox(
                  height: 40,
                  width: width,
                  child: CustomPaint(
                    painter: _MacOsTrackSliderPainter(
                      fraction: fraction,
                      enabled: widget.enabled,
                      showOverlay:
                          widget.enabled && (_hovered || _dragging || _focused),
                      focused: widget.enabled && _focused,
                      activeColor: widget.activeColor,
                      inactiveColor: widget.inactiveColor,
                      overlayColor: widget.overlayColor,
                      focusColor: widget.focusColor,
                      thumbRadius: _thumbRadius,
                      overlayRadius: _overlayRadius,
                      trackHeight: _trackHeight,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _MacOsTrackSliderPainter extends CustomPainter {
  const _MacOsTrackSliderPainter({
    required this.fraction,
    required this.enabled,
    required this.showOverlay,
    required this.focused,
    required this.activeColor,
    required this.inactiveColor,
    required this.overlayColor,
    required this.focusColor,
    required this.thumbRadius,
    required this.overlayRadius,
    required this.trackHeight,
  });

  final double fraction;
  final bool enabled;
  final bool showOverlay;
  final bool focused;
  final Color activeColor;
  final Color inactiveColor;
  final Color overlayColor;
  final Color focusColor;
  final double thumbRadius;
  final double overlayRadius;
  final double trackHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final cy = size.height / 2;
    final trackLeft = overlayRadius;
    final trackRight = (size.width - overlayRadius).clamp(
      trackLeft,
      size.width,
    );
    final thumbX = trackLeft + (trackRight - trackLeft) * fraction;
    final trackRadius = Radius.circular(trackHeight / 2);

    canvas.drawRRect(
      RRect.fromLTRBR(
        trackLeft,
        cy - trackHeight / 2,
        trackRight,
        cy + trackHeight / 2,
        trackRadius,
      ),
      Paint()..color = inactiveColor,
    );

    if (thumbX > trackLeft) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          trackLeft,
          cy - trackHeight / 2,
          thumbX,
          cy + trackHeight / 2,
          trackRadius,
        ),
        Paint()
          ..color = enabled
              ? activeColor
              : activeColor.withValues(alpha: AppOpacity.disabled),
      );
    }

    final thumbCenter = Offset(thumbX, cy);
    if (showOverlay) {
      canvas.drawCircle(
        thumbCenter,
        overlayRadius,
        Paint()..color = overlayColor,
      );
    }

    final thumbPath = Path()
      ..addOval(Rect.fromCircle(center: thumbCenter, radius: thumbRadius));
    canvas.drawShadow(
      thumbPath,
      AppChromeColors.black.withValues(alpha: AppOpacity.borderSubtle),
      2.0,
      true,
    );
    canvas.drawCircle(
      thumbCenter,
      thumbRadius,
      Paint()
        ..color = enabled
            ? AppChromeColors.white
            : AppChromeColors.white.withValues(alpha: AppOpacity.mutedHover),
    );
    if (focused) {
      canvas.drawCircle(
        thumbCenter,
        thumbRadius + 2.0,
        Paint()
          ..color = focusColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MacOsTrackSliderPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.enabled != enabled ||
      oldDelegate.showOverlay != showOverlay ||
      oldDelegate.focused != focused ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.overlayColor != overlayColor ||
      oldDelegate.focusColor != focusColor;
}
