import 'package:flutter/material.dart';

import '../theme/app_motion.dart';
import '../theme/app_tokens.dart';
import '../theme/theme_context_extensions.dart';

/// 弹簧回弹开关控件 (`27-toggle`)
///
/// 适用场景：设置页开关行、参数面板布尔选项。
/// 动画特征：
/// - 滑块以 350ms `toggleBounce` 弹簧曲线横向穿梭并伴随轻微过冲；
/// - 轨道颜色按 150ms `smoothOut` 平滑交叉渐变；
/// - 首次挂载直接处于目标状态，不触发多余回弹动画；减弱动态效果开启时即时切换。
class AppSwitch extends StatefulWidget {
  /// 当前开关状态
  final bool value;

  /// 状态变更回调；为 null 时呈禁用态
  final ValueChanged<bool>? onChanged;

  /// 轨道宽度，默认 38.0
  final double width;

  /// 轨道高度，默认 22.0
  final double height;

  /// 开启态轨道颜色 (默认取主题 `primary`)
  final Color? activeColor;

  /// 关闭态轨道颜色 (默认取主题 `mutedBackground`)
  final Color? inactiveColor;

  /// 滑块颜色 (默认纯白)
  final Color? thumbColor;

  /// 无障碍语义标签
  final String? semanticLabel;

  const AppSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.width = 38.0,
    this.height = 22.0,
    this.activeColor,
    this.inactiveColor,
    this.thumbColor,
    this.semanticLabel,
  });

  @override
  State<AppSwitch> createState() => _AppSwitchState();
}

class _AppSwitchState extends State<AppSwitch>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final CurvedAnimation _thumbCurve;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.medium,
      value: widget.value ? 1.0 : 0.0,
    );
    _thumbCurve = CurvedAnimation(
      parent: _controller,
      curve: AppMotionCurves.toggleBounce,
      reverseCurve: AppMotionCurves.toggleBounce.flipped,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = widget.value ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (_reduceMotion) {
        _controller.value = widget.value ? 1.0 : 0.0;
      } else if (widget.value) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _thumbCurve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.onChanged != null;
    final activeTrack = widget.activeColor ?? colors.primary;
    final inactiveTrack = widget.inactiveColor ?? colors.mutedBackground;
    final inactiveThumb = widget.thumbColor ?? Colors.white;
    final activeThumb =
        widget.thumbColor ??
        (widget.activeColor == null ? colors.onPrimary : Colors.white);

    final thumbDiameter = (widget.height - 4.0).clamp(10.0, widget.height);
    final travel = (widget.width - thumbDiameter - 4.0).clamp(
      0.0,
      widget.width,
    );

    Widget control = Semantics(
      toggled: widget.value,
      enabled: enabled,
      label: widget.semanticLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
          child: Opacity(
            opacity: enabled ? 1.0 : 0.5,
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) {
                final colorT = AppMotionCurves.smoothOut
                    .transform(_controller.value)
                    .clamp(0.0, 1.0);
                final trackColor =
                    Color.lerp(inactiveTrack, activeTrack, colorT) ??
                    inactiveTrack;
                final borderColor =
                    Color.lerp(
                      colors.borderDefault,
                      activeTrack.withValues(alpha: 0.0),
                      colorT,
                    ) ??
                    colors.borderDefault;
                final thumbFill =
                    Color.lerp(inactiveThumb, activeThumb, colorT) ??
                    inactiveThumb;
                final thumbLeft = 2.0 + travel * _thumbCurve.value;

                return Container(
                  width: widget.width,
                  height: widget.height,
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: borderColor, width: 1),
                  ),
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned(
                        left: thumbLeft,
                        child: Container(
                          width: thumbDiameter,
                          height: thumbDiameter,
                          decoration: BoxDecoration(
                            color: thumbFill,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.16),
                                blurRadius: 3,
                                offset: const Offset(0, 1),
                              ),
                            ],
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
      ),
    );

    return control;
  }
}

/// 路径描边复选框 (`25-checkbox-check`)
///
/// 适用场景：多选列表、参数启用复选框、同意条款确认框。
/// 动画特征：方框背景 150ms 填充，勾选路径 350ms 描边绘出；取消勾选时 150ms 快速收回。
class AppCheckbox extends StatefulWidget {
  /// 当前勾选状态
  final bool value;

  /// 状态变更回调；为 null 时呈禁用态
  final ValueChanged<bool>? onChanged;

  /// 方框边长，默认 18.0
  final double size;

  /// 圆角半径，默认 5.0
  final double borderRadius;

  /// 选中填充色 (默认取主题 `primary`)
  final Color? activeColor;

  /// 未选中边框色 (默认取主题 `borderHover`)
  final Color? borderColor;

  /// 勾选对勾颜色 (默认纯白)
  final Color? checkColor;

  /// 可选右侧文本标签
  final String? label;

  /// 标签文本样式
  final TextStyle? labelStyle;

  /// 无障碍语义标签
  final String? semanticLabel;

  const AppCheckbox({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 18.0,
    this.borderRadius = 5.0,
    this.activeColor,
    this.borderColor,
    this.checkColor,
    this.label,
    this.labelStyle,
    this.semanticLabel,
  });

  @override
  State<AppCheckbox> createState() => _AppCheckboxState();
}

class _AppCheckboxState extends State<AppCheckbox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AppMotionDurations.medium,
      reverseDuration: AppMotionDurations.quick,
      value: widget.value ? 1.0 : 0.0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = widget.value ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppCheckbox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value != widget.value) {
      if (_reduceMotion) {
        _controller.value = widget.value ? 1.0 : 0.0;
      } else if (widget.value) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = widget.onChanged != null;
    final activeBg = widget.activeColor ?? colors.primary;
    final inactiveBorder = widget.borderColor ?? colors.borderHover;
    final strokeColor =
        widget.checkColor ??
        (widget.activeColor == null ? colors.onPrimary : Colors.white);
    final boxDuration = AppMotion.resolveDuration(
      context,
      AppMotionDurations.quick,
    );

    final box = AnimatedContainer(
      duration: boxDuration,
      curve: AppMotionCurves.smoothOut,
      width: widget.size,
      height: widget.size,
      decoration: BoxDecoration(
        color: widget.value ? activeBg : colors.cardBackground,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(
          color: widget.value ? activeBg : inactiveBorder,
          width: 1.5,
        ),
      ),
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final t = AppMotionCurves.smoothOut
              .transform(_controller.value)
              .clamp(0.0, 1.0);
          return CustomPaint(
            painter: _CheckboxCheckPainter(
              progress: t,
              color: strokeColor,
              strokeWidth: (widget.size * 0.12).clamp(1.6, 2.6),
            ),
          );
        },
      ),
    );

    Widget content = box;
    if (widget.label != null && widget.label!.isNotEmpty) {
      content = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          box,
          const SizedBox(width: AppSpacing.sm),
          Flexible(
            child: Text(
              widget.label!,
              style:
                  widget.labelStyle ??
                  TextStyle(fontSize: 13, color: colors.textPrimary),
            ),
          ),
        ],
      );
    }

    return Semantics(
      checked: widget.value,
      enabled: enabled,
      label: widget.semanticLabel ?? widget.label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: enabled ? () => widget.onChanged!(!widget.value) : null,
          child: Opacity(opacity: enabled ? 1.0 : 0.5, child: content),
        ),
      ),
    );
  }
}

class _CheckboxCheckPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;

  const _CheckboxCheckPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.0) return;

    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.53)
      ..lineTo(size.width * 0.42, size.height * 0.74)
      ..lineTo(size.width * 0.78, size.height * 0.28);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (progress >= 1.0) {
      canvas.drawPath(path, paint);
      return;
    }

    for (final metric in path.computeMetrics()) {
      canvas.drawPath(
        metric.extractPath(0.0, metric.length * progress),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CheckboxCheckPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
