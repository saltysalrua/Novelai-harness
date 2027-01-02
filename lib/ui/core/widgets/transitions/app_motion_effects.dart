part of '../app_transitions.dart';

/// 交错上升揭示动效 (`18-texts-reveal`)
///
/// 适用场景：空状态主副标题、引导步骤、分步卡片列表入场。
/// 动画特征：按 [index] * [staggerDelay] 延迟后 500ms 升起淡入 (12px + 可选 3px 模糊)；
/// 退场解耦为静默 200ms 纯淡出 (无反向位移与交错)。
class AppStaggerReveal extends StatefulWidget {
  /// 子组件
  final Widget child;

  /// 在同组中的顺序索引 (0 起)
  final int index;

  /// 是否可见；切换为 false 时执行静默淡出
  final bool visible;

  /// 入场时长，默认 [AppMotionDurations.verySlow] (500ms)
  final Duration duration;

  /// 单步交错延迟，默认 [AppMotionDurations.stagger] (40ms)
  final Duration staggerDelay;

  /// 退场淡出时长，默认 [AppMotionDurations.staggerExit] (200ms)
  final Duration exitDuration;

  /// 垂直上升距离，默认 [AppMotionDistances.medium] (12.0)
  final double distance;

  /// 模糊半径，默认 [AppMotionBlurs.medium] (3.0)
  final double blurSigma;

  /// 是否在入场时叠加模糊，默认 false
  final bool enableBlur;

  /// 缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve curve;

  /// 最大交错索引上限，防止超长列表等待过久，默认 12
  final int maxStaggerIndex;

  const AppStaggerReveal({
    super.key,
    required this.child,
    this.index = 0,
    this.visible = true,
    this.duration = AppMotionDurations.verySlow,
    this.staggerDelay = AppMotionDurations.stagger,
    this.exitDuration = AppMotionDurations.staggerExit,
    this.distance = AppMotionDistances.medium,
    this.blurSigma = AppMotionBlurs.medium,
    this.enableBlur = false,
    this.curve = AppMotionCurves.smoothOut,
    this.maxStaggerIndex = 12,
  });

  @override
  State<AppStaggerReveal> createState() => _AppStaggerRevealState();
}

class _AppStaggerRevealState extends State<AppStaggerReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Timer? _delayTimer;
  bool _reduceMotion = false;
  bool _exiting = false;

  @override
  void initState() {
    super.initState();
    final skipInitialEnter =
        widget.visible &&
        widget.duration == Duration.zero &&
        widget.staggerDelay == Duration.zero;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      reverseDuration: widget.exitDuration,
      value: skipInitialEnter ? 1.0 : 0.0,
    );
    if (widget.visible && !skipInitialEnter) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.visible) _scheduleEnter();
      });
    }
  }

  void _scheduleEnter() {
    _delayTimer?.cancel();
    _exiting = false;
    if (_reduceMotion) {
      _controller.value = 1.0;
      return;
    }
    final clampedIndex = widget.index.clamp(0, widget.maxStaggerIndex);
    final delay = widget.staggerDelay * clampedIndex;
    if (delay == Duration.zero) {
      _controller.forward(from: 0.0);
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted && widget.visible) {
          _controller.forward(from: 0.0);
        }
      });
    }
  }

  void _playExit() {
    _delayTimer?.cancel();
    if (_reduceMotion) {
      _controller.value = 0.0;
      return;
    }
    _exiting = true;
    _controller.reverse();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _delayTimer?.cancel();
      _controller.value = widget.visible ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppStaggerReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.duration;
    _controller.reverseDuration = widget.exitDuration;
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _scheduleEnter();
      } else {
        _playExit();
      }
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduceMotion) {
      return widget.visible ? widget.child : const SizedBox.shrink();
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (!widget.visible && _controller.isDismissed) {
          return const SizedBox.shrink();
        }
        // 注：保持入场、完成态与退场的 Element 树深度一致，避免子组件 State 在状态切换瞬间被卸载重挂载；
        // Opacity 在 opacity == 1.0 时于 RenderOpacity 自动短路零 saveLayer。
        final double opacity;
        final Offset offset;
        final double sigma;
        if (_exiting) {
          opacity = AppMotion.evaluateDirectionalCurve(
            _controller.value,
            isClosing: true,
            forwardCurve: AppMotionCurves.out,
          ).clamp(0.0, 1.0);
          offset = Offset.zero;
          sigma = 0.0;
        } else {
          final t = widget.curve.transform(_controller.value).clamp(0.0, 1.0);
          opacity = t;
          offset = Offset(0, widget.distance * (1.0 - t));
          sigma = widget.blurSigma * (1.0 - t);
        }
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: offset,
            child: _maybeBlur(
              enableBlur: widget.enableBlur,
              sigma: sigma,
              child: child!,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 桌面端元素悬停微抬升与回弹动效 (`11-avatar-group-hover` 风格)
///
/// 适用场景：标签胶囊、工具按钮、头像/缩略图条目悬停反馈。
/// 动画特征：方向感知曲线——悬停进入使用平滑 `smoothOut`，移出使用 `bounceStrong` 回弹；
/// 严格仅作用于空间位移与缩放，不用于透明度或颜色插值。
class AppHoverLift extends StatefulWidget {
  /// 子组件
  final Widget child;

  /// 悬停垂直偏移 (负值向上抬升)，默认 [AppMotionDistances.avatarLift] (-4.0)
  final double lift;

  /// 悬停缩放比例，默认 [AppMotionScales.avatarHover] (1.05)
  final double hoverScale;

  /// 过渡时长，默认 [AppMotionDurations.avatarHover] (320ms)
  final Duration duration;

  /// 移入缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve easeIn;

  /// 移出回弹曲线，默认 [AppMotionCurves.bounceStrong] (仅限空间变换)
  final Curve easeOut;

  /// 可选点击回调
  final VoidCallback? onTap;

  /// 鼠标指针样式，默认有 [onTap] 时为 [SystemMouseCursors.click]
  final MouseCursor? cursor;

  /// 是否启用抬升动效，默认 true
  final bool enabled;

  const AppHoverLift({
    super.key,
    required this.child,
    this.lift = AppMotionDistances.avatarLift,
    this.hoverScale = AppMotionScales.avatarHover,
    this.duration = AppMotionDurations.avatarHover,
    this.easeIn = AppMotionCurves.smoothOut,
    this.easeOut = AppMotionCurves.bounceStrong,
    this.onTap,
    this.cursor,
    this.enabled = true,
  });

  @override
  State<AppHoverLift> createState() => _AppHoverLiftState();
}

class _AppHoverLiftState extends State<AppHoverLift>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  CurvedAnimation? _curved;
  bool _reduceMotion = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _updateCurvedAnimation();
  }

  void _updateCurvedAnimation() {
    _curved?.dispose();
    _curved = CurvedAnimation(
      parent: _controller,
      curve: widget.easeIn,
      reverseCurve: AppMotion.reverseCurve(widget.easeOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppHoverLift oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.easeIn != widget.easeIn ||
        oldWidget.easeOut != widget.easeOut) {
      _updateCurvedAnimation();
    }
    if (!widget.enabled && _controller.value != 0.0) {
      _controller.value = 0.0;
    }
  }

  @override
  void dispose() {
    _curved?.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _setHovered(bool hovered) {
    if (!widget.enabled || _reduceMotion) return;
    if (hovered) {
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final effectiveCursor =
        widget.cursor ??
        (widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer);

    Widget content = widget.child;
    if (widget.onTap != null) {
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: content,
      );
    }

    if (!widget.enabled || _reduceMotion) {
      return MouseRegion(cursor: effectiveCursor, child: content);
    }

    final curved = _curved!;
    return MouseRegion(
      cursor: effectiveCursor,
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: AnimatedBuilder(
        animation: curved,
        builder: (context, child) {
          final t = curved.value;
          final dy = widget.lift * t;
          final scale = 1.0 + (widget.hoverScale - 1.0) * t;
          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(scale: scale, child: child),
          );
        },
        child: content,
      ),
    );
  }
}

/// 4x4 点阵加载器动效模式 (`31-matrix-loader`)
enum AppMatrixDotVariant {
  /// 逐列横向扫描
  scan,

  /// 错位闪烁
  twinkle,

  /// 外环顺时针绕行 (中心 4 点保持稳定)
  orbit,

  /// 中心向外脉冲
  pulse,
}

/// 4x4 微型点阵加载指示器 (`31-matrix-loader`)
///
/// 适用场景：状态栏内联加载、紧凑按钮内指示、表格单元等待态。
/// 相比传统旋转 Spinner 更克制安静；全部绘制在单个 `CustomPainter` 内完成，零 Widget 帧重建。
class AppMatrixDotLoader extends StatefulWidget {
  /// 动效模式，默认 [AppMatrixDotVariant.scan]
  final AppMatrixDotVariant variant;

  /// 是否省略四角点位呈现圆角点阵，默认 false
  final bool rounded;

  /// 单个圆点/方点边长，默认 2.0
  final double dotSize;

  /// 点与点之间的间距，默认 2.0
  final double gap;

  /// 静息点颜色 (默认取主题 `borderHover`)
  final Color? baseColor;

  /// 激活高亮颜色 (默认取主题 `primary`)
  final Color? activeColor;

  /// 完整周期时长，默认 [AppMotionDurations.matrixCycle] (1200ms)
  final Duration cycleDuration;

  /// 脉冲缓动曲线，默认 [AppMotionCurves.inOut]
  final Curve curve;

  /// 可选外层正方形容器边长（非空时自动使用 `SizedBox.square` + `Center` 居中包裹）
  final double? boxSize;

  final bool _tintBaseWithActive;

  const AppMatrixDotLoader({
    super.key,
    this.variant = AppMatrixDotVariant.scan,
    this.rounded = false,
    this.dotSize = 2.0,
    this.gap = 2.0,
    this.baseColor,
    this.activeColor,
    this.cycleDuration = AppMotionDurations.matrixCycle,
    this.curve = AppMotionCurves.inOut,
    this.boxSize,
  }) : _tintBaseWithActive = false;

  /// 内联紧凑轨道加载预设（14x14 居中圆角轨道点阵，默认以 `activeColor` + `AppOpacity.borderSubtle` 作为静息点）
  const AppMatrixDotLoader.inlineOrbit({
    super.key,
    this.dotSize = 1.9,
    this.gap = 1.4,
    this.baseColor,
    this.activeColor,
    this.cycleDuration = AppMotionDurations.matrixCycle,
    this.curve = AppMotionCurves.inOut,
    this.boxSize = 14.0,
  }) : variant = AppMatrixDotVariant.orbit,
       rounded = true,
       _tintBaseWithActive = true;

  @override
  State<AppMatrixDotLoader> createState() => _AppMatrixDotLoaderState();
}

class _AppMatrixDotLoaderState extends State<AppMatrixDotLoader>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;
  bool _pendingRepeat = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.cycleDuration,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _pendingRepeat = false;
      _controller.stop();
      _controller.value = 0.25;
    } else {
      _startRepeatSafely(
        controller: _controller,
        isPending: _pendingRepeat,
        markPending: () => _pendingRepeat = true,
        clearPending: () => _pendingRepeat = false,
        canRepeat: () => mounted && !_reduceMotion,
      );
    }
  }

  @override
  void didUpdateWidget(covariant AppMatrixDotLoader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cycleDuration != widget.cycleDuration) {
      _controller.duration = widget.cycleDuration;
      if (!_reduceMotion) {
        _startRepeatSafely(
          controller: _controller,
          isPending: _pendingRepeat,
          markPending: () => _pendingRepeat = true,
          clearPending: () => _pendingRepeat = false,
          canRepeat: () => mounted && !_reduceMotion,
        );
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
    final active = widget.activeColor ?? colors.primary;
    final base =
        widget.baseColor ??
        (widget._tintBaseWithActive
            ? active.withValues(alpha: AppOpacity.borderSubtle)
            : colors.borderHover);
    final totalSide = widget.dotSize * 4 + widget.gap * 3;

    final loader = RepaintBoundary(
      child: SizedBox.square(
        dimension: totalSide,
        child: CustomPaint(
          painter: _MatrixDotPainter(
            phase: _controller,
            variant: widget.variant,
            rounded: widget.rounded,
            dotSize: widget.dotSize,
            gap: widget.gap,
            baseColor: base,
            activeColor: active,
            curve: widget.curve,
            reduceMotion: _reduceMotion,
          ),
        ),
      ),
    );

    final boxSize = widget.boxSize;
    if (boxSize != null) {
      return SizedBox.square(
        dimension: boxSize,
        child: Center(child: loader),
      );
    }
    return loader;
  }
}

class _MatrixDotPainter extends CustomPainter {
  static const List<int> _corners = [0, 3, 12, 15];
  static const List<int> _ring = [1, 2, 7, 11, 14, 13, 8, 4];
  static const List<int> _inner = [5, 6, 9, 10];
  static const List<int> _twinkleOrder = [
    7,
    2,
    11,
    5,
    14,
    9,
    0,
    12,
    3,
    15,
    6,
    10,
    13,
    1,
    8,
    4,
  ];

  final Animation<double> phase;
  final AppMatrixDotVariant variant;
  final bool rounded;
  final double dotSize;
  final double gap;
  final Color baseColor;
  final Color activeColor;
  final Curve curve;
  final bool reduceMotion;

  const _MatrixDotPainter({
    required this.phase,
    required this.variant,
    required this.rounded,
    required this.dotSize,
    required this.gap,
    required this.baseColor,
    required this.activeColor,
    required this.curve,
    required this.reduceMotion,
  }) : super(repaint: phase);

  double _pulseIntensity(double localPhase) {
    // 对齐 31-matrix-loader 关键帧: 0% -> base, 15% -> active, 45% -> base, 100% -> base
    final p = localPhase - localPhase.floorToDouble();
    if (p <= 0.15) {
      return curve.transform((p / 0.15).clamp(0.0, 1.0)).clamp(0.0, 1.0);
    }
    if (p <= 0.45) {
      return (1.0 - curve.transform(((p - 0.15) / 0.30).clamp(0.0, 1.0))).clamp(
        0.0,
        1.0,
      );
    }
    return 0.0;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..style = PaintingStyle.fill;
    final step = dotSize + gap;
    final radius = Radius.circular(dotSize * 0.25);
    final currentPhase = phase.value;

    for (var idx = 0; idx < 16; idx++) {
      if (rounded && _corners.contains(idx)) continue;

      final row = idx ~/ 4;
      final col = idx % 4;
      double intensity;

      if (reduceMotion) {
        intensity = _inner.contains(idx) ? 0.65 : 0.2;
      } else {
        switch (variant) {
          case AppMatrixDotVariant.scan:
            final delayFrac = col / 10.0;
            intensity = _pulseIntensity(currentPhase - delayFrac + 1.0);
          case AppMatrixDotVariant.twinkle:
            final delayFrac = _twinkleOrder[idx] / 16.0;
            intensity = _pulseIntensity(currentPhase - delayFrac + 1.0);
          case AppMatrixDotVariant.orbit:
            final ringIndex = _ring.indexOf(idx);
            if (ringIndex == -1) {
              intensity = 0.0;
            } else {
              final delayFrac = ringIndex / 8.0;
              intensity = _pulseIntensity(currentPhase - delayFrac + 1.0);
            }
          case AppMatrixDotVariant.pulse:
            final delayFrac = _inner.contains(idx) ? 0.0 : 0.16;
            intensity = _pulseIntensity(currentPhase - delayFrac + 1.0);
        }
      }

      paint.color = Color.lerp(baseColor, activeColor, intensity) ?? baseColor;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(col * step, row * step, dotSize, dotSize),
        radius,
      );
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _MatrixDotPainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.variant != variant ||
        oldDelegate.rounded != rounded ||
        oldDelegate.dotSize != dotSize ||
        oldDelegate.gap != gap ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.curve != curve ||
        oldDelegate.reduceMotion != reduceMotion;
  }
}
