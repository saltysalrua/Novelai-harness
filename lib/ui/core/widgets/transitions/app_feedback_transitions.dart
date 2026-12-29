part of '../app_transitions.dart';

/// 文本流光扫掠动效 (`15-shimmer-text`)
///
/// 适用场景："生成中…"、"正在分析提示词…" 等需要持续生命感的进行中文案。
/// 动画特征：2000ms 线性 `ShaderMask` 高光带扫掠；减弱动态效果开启时自动退化为静态文本。
class AppShimmerText extends StatefulWidget {
  /// 展示文本
  final String text;

  /// 文本样式
  final TextStyle? style;

  /// 底色 (默认取主题 `textMuted`)
  final Color? baseColor;

  /// 高光扫掠色 (默认取主题 `textPrimary`)
  final Color? highlightColor;

  /// 单轮扫掠周期，默认 [AppMotionDurations.shimmer] (2000ms)
  final Duration duration;

  /// 高光带宽度占总宽比例 (0.05 ~ 0.8)，默认 0.28
  final double bandWidth;

  /// 是否开启流光动画；false 时静默渲染纯底色文本
  final bool enabled;

  /// 文本对齐方式
  final TextAlign? textAlign;

  /// 最大行数
  final int? maxLines;

  /// 溢出处理方式
  final TextOverflow? overflow;

  const AppShimmerText({
    super.key,
    required this.text,
    this.style,
    this.baseColor,
    this.highlightColor,
    this.duration = AppMotionDurations.shimmer,
    this.bandWidth = 0.28,
    this.enabled = true,
    this.textAlign,
    this.maxLines,
    this.overflow,
  });

  @override
  State<AppShimmerText> createState() => _AppShimmerTextState();
}

class _AppShimmerTextState extends State<AppShimmerText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;
  bool _pendingRepeat = false;

  bool get _shouldAnimate => widget.enabled && !_reduceMotion;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant AppShimmerText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.duration != widget.duration) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    if (_shouldAnimate) {
      _startRepeatSafely(
        controller: _controller,
        isPending: _pendingRepeat,
        markPending: () => _pendingRepeat = true,
        clearPending: () => _pendingRepeat = false,
        canRepeat: () => mounted && _shouldAnimate,
      );
    } else {
      _pendingRepeat = false;
      if (_controller.isAnimating) {
        _controller.stop();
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
    final effectiveBase = widget.baseColor ?? colors.textMuted;
    final effectiveHighlight = widget.highlightColor ?? colors.textPrimary;

    if (!_shouldAnimate) {
      return Text(
        widget.text,
        style: (widget.style ?? const TextStyle()).copyWith(
          color: effectiveBase,
        ),
        textAlign: widget.textAlign,
        maxLines: widget.maxLines,
        overflow: widget.overflow,
      );
    }

    final halfBand = (widget.bandWidth.clamp(0.05, 0.8)) / 2.0;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) {
          final center = -halfBand + _controller.value * (1.0 + halfBand * 2.0);
          final start = center - halfBand;
          final end = center + halfBand;
          return ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (bounds) {
              return LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [effectiveBase, effectiveHighlight, effectiveBase],
                stops: [start, center, end],
              ).createShader(bounds);
            },
            child: child,
          );
        },
        child: Text(
          widget.text,
          style: (widget.style ?? const TextStyle()).copyWith(
            color: AppChromeColors.white,
          ),
          textAlign: widget.textAlign,
          maxLines: widget.maxLines,
          overflow: widget.overflow,
        ),
      ),
    );
  }
}

/// AI 思考阶段状态播报动效 (`28-thinking-states`)
///
/// 适用场景：Agent 推理/工具调用实时状态行 ("分析构图…" -> "检索标签…" -> "生成中…")。
/// 组合 [AppShimmerText] 持续扫掠与 [AppTextSwap] 垂直微滑动切换。
class AppThinkingStatus extends StatelessWidget {
  /// 当前状态文案
  final String status;

  /// 文本样式
  final TextStyle? style;

  /// 底色
  final Color? baseColor;

  /// 流光高亮色
  final Color? highlightColor;

  /// 流光周期，默认 [AppMotionDurations.shimmer] (2000ms)
  final Duration shimmerDuration;

  /// 状态切换时长，默认 [AppMotionDurations.thinkSwap] (150ms)
  final Duration swapDuration;

  /// 切换滑移距离，默认 [AppMotionDistances.base] (8.0)
  final double slideDistance;

  /// 模糊半径，默认 [AppMotionBlurs.small] (2.0)
  final double blurSigma;

  /// 是否启用切换模糊，默认 true
  final bool enableBlur;

  /// 是否持续流光，默认 true
  final bool shimmering;

  /// 对齐方式，默认 [Alignment.centerLeft]
  final AlignmentGeometry alignment;

  /// 最大行数
  final int? maxLines;

  /// 溢出处理
  final TextOverflow? overflow;

  const AppThinkingStatus({
    super.key,
    required this.status,
    this.style,
    this.baseColor,
    this.highlightColor,
    this.shimmerDuration = AppMotionDurations.shimmer,
    this.swapDuration = AppMotionDurations.thinkSwap,
    this.slideDistance = AppMotionDistances.base,
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = true,
    this.shimmering = true,
    this.alignment = Alignment.centerLeft,
    this.maxLines,
    this.overflow,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final effectiveSwap = reduceMotion ? Duration.zero : swapDuration;
    final activeKey = ValueKey<String>(status);

    return AnimatedSwitcher(
      duration: effectiveSwap,
      reverseDuration: effectiveSwap,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: alignment,
          children: [...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (targetChild, animation) {
        if (reduceMotion) return targetChild;
        final isIncoming = targetChild.key == activeKey;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, innerChild) {
            final t = AppMotionCurves.inOut
                .transform(animation.value)
                .clamp(0.0, 1.0);
            final dy = isIncoming
                ? slideDistance * (1.0 - t)
                : -slideDistance * (1.0 - t);
            final sigma = blurSigma * (1.0 - t);
            return Opacity(
              opacity: t,
              child: Transform.translate(
                offset: Offset(0, dy),
                child: _maybeBlur(
                  enableBlur: enableBlur,
                  sigma: sigma,
                  child: innerChild!,
                ),
              ),
            );
          },
          child: targetChild,
        );
      },
      child: AppShimmerText(
        key: activeKey,
        text: status,
        style: style,
        baseColor: baseColor,
        highlightColor: highlightColor,
        duration: shimmerDuration,
        enabled: shimmering,
        maxLines: maxLines,
        overflow: overflow,
      ),
    );
  }
}

/// 完成确认动态勾选图标 (`10-success-check`)
///
/// 适用场景：保存成功、导出完成、复制/上传完成确认反馈。
/// 动画特征：500ms 路径描边绘制 (延迟 80ms 启动) + 淡入 + 轻量缩放与 Y 轴微弹跳。
class AppSuccessCheck extends StatefulWidget {
  /// 是否展示
  final bool visible;

  /// 变更此键值可在保持 [visible] 为 true 时重播入场动效
  final Object? replayKey;

  /// 图标尺寸 (正方形边长)，默认 24.0
  final double size;

  /// 描边颜色 (默认取主题 `success`)
  final Color? color;

  /// 线条粗细，默认 2.4
  final double strokeWidth;

  /// 主动画时长，默认 [AppMotionDurations.verySlow] (500ms)
  final Duration duration;

  /// 路径绘制延迟，默认 [AppMotionDurations.micro] (80ms)
  final Duration pathDelay;

  /// 垂直微弹跳入场偏移，默认 6.0
  final double bobDistance;

  /// 是否绘制外圈圆环，默认 false
  final bool showCircle;

  /// 挂载时若 [visible] 为 true 是否直接播放动画，默认 true
  final bool animateOnMount;

  const AppSuccessCheck({
    super.key,
    this.visible = true,
    this.replayKey,
    this.size = 24.0,
    this.color,
    this.strokeWidth = 2.4,
    this.duration = AppMotionDurations.verySlow,
    this.pathDelay = AppMotionDurations.micro,
    this.bobDistance = 6.0,
    this.showCircle = false,
    this.animateOnMount = true,
  });

  @override
  State<AppSuccessCheck> createState() => _AppSuccessCheckState();
}

class _AppSuccessCheckState extends State<AppSuccessCheck>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;

  Duration get _totalDuration => widget.duration + widget.pathDelay;

  @override
  void initState() {
    super.initState();
    final initialVal = widget.visible
        ? (widget.animateOnMount ? 0.0 : 1.0)
        : 0.0;
    _controller = AnimationController(
      vsync: this,
      duration: _totalDuration,
      value: initialVal,
    );
    if (widget.visible && widget.animateOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_reduceMotion) {
          _controller.value = 1.0;
        } else {
          _controller.forward(from: 0.0);
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion && widget.visible) {
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppSuccessCheck oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_controller.duration != _totalDuration) {
      _controller.duration = _totalDuration;
    }
    if (widget.visible &&
        (!oldWidget.visible || widget.replayKey != oldWidget.replayKey)) {
      if (_reduceMotion) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    } else if (!widget.visible && oldWidget.visible) {
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) {
      return SizedBox.square(dimension: widget.size);
    }

    final effectiveColor = widget.color ?? context.colors.success;

    if (_reduceMotion) {
      return SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: _SuccessCheckPainter(
            progress: 1.0,
            color: effectiveColor,
            strokeWidth: widget.strokeWidth,
            showCircle: widget.showCircle,
          ),
        ),
      );
    }

    final totalMs = _totalDuration.inMilliseconds;
    final delayFrac = totalMs > 0
        ? (widget.pathDelay.inMilliseconds / totalMs).clamp(0.0, 0.9)
        : 0.0;
    final mainEndFrac = totalMs > 0
        ? (widget.duration.inMilliseconds / totalMs).clamp(0.1, 1.0)
        : 1.0;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final v = _controller.value;
          final mainRaw = (v / mainEndFrac).clamp(0.0, 1.0);
          final safeT = AppMotionCurves.smoothOut
              .transform(mainRaw)
              .clamp(0.0, 1.0);
          final bobT = AppMotionCurves.toggleBounce.transform(mainRaw);
          final pathRaw = delayFrac < 1.0
              ? ((v - delayFrac) / (1.0 - delayFrac)).clamp(0.0, 1.0)
              : 1.0;
          final pathT = AppMotionCurves.smoothOut
              .transform(pathRaw)
              .clamp(0.0, 1.0);

          final scale = 0.84 + 0.16 * safeT;
          final dy = widget.bobDistance * (1.0 - bobT);

          return Opacity(
            opacity: safeT,
            child: Transform.translate(
              offset: Offset(0, dy),
              child: Transform.scale(
                scale: scale,
                child: SizedBox.square(
                  dimension: widget.size,
                  child: CustomPaint(
                    painter: _SuccessCheckPainter(
                      progress: pathT,
                      color: effectiveColor,
                      strokeWidth: widget.strokeWidth,
                      showCircle: widget.showCircle,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SuccessCheckPainter extends CustomPainter {
  final double progress;
  final Color color;
  final double strokeWidth;
  final bool showCircle;

  const _SuccessCheckPainter({
    required this.progress,
    required this.color,
    required this.strokeWidth,
    required this.showCircle,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (showCircle) {
      final radius = (size.shortestSide - strokeWidth) / 2.0;
      canvas.drawCircle(
        Offset(size.width / 2, size.height / 2),
        radius,
        paint..color = color.withValues(alpha: AppOpacity.borderSubtle),
      );
      paint.color = color;
    }

    if (progress <= 0.0) return;

    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.52)
      ..lineTo(size.width * 0.42, size.height * 0.72)
      ..lineTo(size.width * 0.78, size.height * 0.30);

    if (progress >= 1.0) {
      canvas.drawPath(path, paint);
      return;
    }

    for (final metric in path.computeMetrics()) {
      final extracted = metric.extractPath(0.0, metric.length * progress);
      canvas.drawPath(extracted, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _SuccessCheckPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.showCircle != showCircle;
  }
}

/// 错误晃动控制器 (供 [AppErrorShake] 命令式触发)
class AppErrorShakeController extends ChangeNotifier
    with SafeChangeNotifierMixin {
  int _count = 0;

  /// 当前触发计数
  int get count => _count;

  /// 触发一次水平错误晃动
  void shake() {
    _count++;
    notifyListeners();
  }
}

/// 分段贝塞尔水平错误晃动容器 (`12-error-state-shake`)
///
/// 适用场景：表单校验失败、密码/密钥错误、重名提示、非法输入阻断反馈。
/// 动画特征：四段独立 `smoothOut` 曲线分段 (80ms -> 80ms -> 60ms -> 60ms，共 280ms)，
/// 支持通过递增 [trigger] 或调用 [AppErrorShakeController.shake] 随时重播。
class AppErrorShake extends StatefulWidget {
  /// 被包裹的目标组件 (如输入框或按钮)
  final Widget child;

  /// 声明式触发计数器；每当值变大 (且 > 0) 或变化 (非 0) 时重播晃动
  final int trigger;

  /// 可选命令式控制器
  final AppErrorShakeController? controller;

  /// 主摆幅距离，默认 [AppMotionDistances.small] (6.0)
  final double distance;

  /// 二次回弹距离，默认 [AppMotionDistances.shakeOvershoot] (4.0)
  final double overshoot;

  /// 主摆幅单段时长，默认 [AppMotionDurations.shakeLegA] (80ms)
  final Duration legADuration;

  /// 恢复段单段时长，默认 [AppMotionDurations.shakeLegB] (60ms)
  final Duration legBDuration;

  /// 每段使用的缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve segmentCurve;

  const AppErrorShake({
    super.key,
    required this.child,
    this.trigger = 0,
    this.controller,
    this.distance = AppMotionDistances.small,
    this.overshoot = AppMotionDistances.shakeOvershoot,
    this.legADuration = AppMotionDurations.shakeLegA,
    this.legBDuration = AppMotionDurations.shakeLegB,
    this.segmentCurve = AppMotionCurves.smoothOut,
  });

  @override
  State<AppErrorShake> createState() => _AppErrorShakeState();
}

class _AppErrorShakeState extends State<AppErrorShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animController;
  late Animation<double> _offsetAnim;
  bool _reduceMotion = false;

  Duration get _totalDuration =>
      widget.legADuration * 2 + widget.legBDuration * 2;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: _totalDuration,
    );
    _rebuildSequence();
    widget.controller?.addListener(_onControllerShake);
  }

  void _rebuildSequence() {
    final wA = widget.legADuration.inMilliseconds.toDouble().clamp(1.0, 1000.0);
    final wB = widget.legBDuration.inMilliseconds.toDouble().clamp(1.0, 1000.0);
    final curveTween = CurveTween(curve: widget.segmentCurve);
    _offsetAnim = _animController.drive(
      TweenSequence<double>([
        TweenSequenceItem(
          tween: Tween(begin: 0.0, end: widget.distance).chain(curveTween),
          weight: wA,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: widget.distance,
            end: -widget.distance,
          ).chain(curveTween),
          weight: wA,
        ),
        TweenSequenceItem(
          tween: Tween(
            begin: -widget.distance,
            end: widget.overshoot,
          ).chain(curveTween),
          weight: wB,
        ),
        TweenSequenceItem(
          tween: Tween(begin: widget.overshoot, end: 0.0).chain(curveTween),
          weight: wB,
        ),
      ]),
    );
  }

  void _onControllerShake() {
    _playShake();
  }

  void _playShake() {
    if (_reduceMotion) return;
    _animController.forward(from: 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion && _animController.isAnimating) {
      _animController.reset();
    }
  }

  @override
  void didUpdateWidget(covariant AppErrorShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller?.removeListener(_onControllerShake);
      widget.controller?.addListener(_onControllerShake);
    }
    if (oldWidget.legADuration != widget.legADuration ||
        oldWidget.legBDuration != widget.legBDuration ||
        oldWidget.distance != widget.distance ||
        oldWidget.overshoot != widget.overshoot ||
        oldWidget.segmentCurve != widget.segmentCurve) {
      _animController.duration = _totalDuration;
      _rebuildSequence();
    }
    if (widget.trigger != oldWidget.trigger && widget.trigger != 0) {
      _playShake();
    }
  }

  @override
  void dispose() {
    widget.controller?.removeListener(_onControllerShake);
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduceMotion) return widget.child;
    return AnimatedBuilder(
      animation: _offsetAnim,
      builder: (context, child) {
        final dx = _animController.isAnimating ? _offsetAnim.value : 0.0;
        return Transform.translate(offset: Offset(dx, 0), child: child);
      },
      child: widget.child,
    );
  }
}
