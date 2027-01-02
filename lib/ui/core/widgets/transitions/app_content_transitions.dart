part of '../app_transitions.dart';

/// 图标原地切换动效 (`09-icon-swap`)
///
/// 适用场景：同一槽位内两个图标的交替切换 (展开/收起、播放/暂停、复制/已复制)。
/// 动画特征：250ms `easeInOut`，缩微比例 `0.25 -> 1.0` + 淡入淡出 + 可选 2px 轻模糊。
class AppIconSwap extends StatelessWidget {
  /// 当前展示的图标组件 (建议附带唯一 [Key]；或直接传入 [swapKey])
  final Widget child;

  /// 可选切换标识；非空时自动为 [child] 包装 `ValueKey(swapKey)`
  final Object? swapKey;

  /// 过渡时长，默认 [AppMotionDurations.fast] (250ms)
  final Duration duration;

  /// 缓动曲线，默认 [AppMotionCurves.inOut]
  final Curve curve;

  /// 起始缩放比例，默认 [AppMotionScales.iconSwapStart] (0.25)
  final double startScale;

  /// 模糊半径，默认 [AppMotionBlurs.small] (2.0)
  final double blurSigma;

  /// 是否在切换过程中叠加轻量模糊，默认 true
  final bool enableBlur;

  /// 对齐方式，默认 [Alignment.center]
  final AlignmentGeometry alignment;

  const AppIconSwap({
    super.key,
    required this.child,
    this.swapKey,
    this.duration = AppMotionDurations.fast,
    this.curve = AppMotionCurves.inOut,
    this.startScale = AppMotionScales.iconSwapStart,
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = true,
    this.alignment = Alignment.center,
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final effectiveDuration = reduceMotion ? Duration.zero : duration;
    final keyedChild = swapKey != null
        ? KeyedSubtree(key: ValueKey<Object?>(swapKey), child: child)
        : child;

    return AnimatedSwitcher(
      duration: effectiveDuration,
      reverseDuration: effectiveDuration,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: alignment,
          children: [...previousChildren, ?currentChild],
        );
      },
      transitionBuilder: (targetChild, animation) {
        if (reduceMotion) return targetChild;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, innerChild) {
            final t = curve.transform(animation.value).clamp(0.0, 1.0);
            final scale = startScale + (1.0 - startScale) * t;
            final sigma = blurSigma * (1.0 - t);
            return Opacity(
              opacity: t,
              child: Transform.scale(
                scale: scale,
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
      child: keyedChild,
    );
  }
}

/// 文本状态原地切换动效 (`04-text-states-swap`)
///
/// 适用场景：状态标签原地更新 ("生成中…" -> "已完成"、"保存" -> "已保存")。
/// 动画特征：150ms `easeInOut`，旧文本向上退场 (-4px)，新文本从下方滑入 (+4px)，
/// 搭配透明度过渡与可选 2px 轻模糊。
class AppTextSwap extends StatelessWidget {
  /// 当前展示的文本内容 (使用 [AppTextSwap.custom] 时为空)
  final String? text;

  /// 自定义切换标识；非空时优先于 [text] 作为切换键
  final Object? swapKey;

  /// 自定义内容组件 (用于多行/富文本切换场景)
  final Widget? child;

  /// 文本样式
  final TextStyle? style;

  /// 文本对齐方式
  final TextAlign? textAlign;

  /// 最大行数
  final int? maxLines;

  /// 溢出处理方式
  final TextOverflow? overflow;

  /// 切换时长，默认 [AppMotionDurations.quick] (150ms)
  final Duration duration;

  /// 缓动曲线，默认 [AppMotionCurves.inOut]
  final Curve curve;

  /// 垂直滑移距离，默认 [AppMotionDistances.micro] (4.0)
  final double distance;

  /// 模糊半径，默认 [AppMotionBlurs.small] (2.0)
  final double blurSigma;

  /// 是否启用轻量模糊，默认 true
  final bool enableBlur;

  /// 容器对齐方式，默认 [Alignment.centerLeft]
  final AlignmentGeometry alignment;

  const AppTextSwap({
    super.key,
    required String this.text,
    this.swapKey,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.duration = AppMotionDurations.quick,
    this.curve = AppMotionCurves.inOut,
    this.distance = AppMotionDistances.micro,
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = true,
    this.alignment = Alignment.centerLeft,
  }) : child = null;

  /// 自定义子树垂直滑移淡入淡出切换 (仅限单行/双行状态文本或流式摘要等紧凑内联替换)
  ///
  /// 内部基于 [AnimatedSwitcher] 实现；多视图或整页切换禁止使用本组件，
  /// 请遵循 `AGENTS.md` 使用 [AppPageStack] 单向入场以避免文字叠影残留。
  const AppTextSwap.custom({
    super.key,
    required Object this.swapKey,
    required Widget this.child,
    this.duration = AppMotionDurations.quick,
    this.curve = AppMotionCurves.inOut,
    this.distance = AppMotionDistances.micro,
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = true,
    this.alignment = Alignment.centerLeft,
  }) : text = null,
       style = null,
       textAlign = null,
       maxLines = null,
       overflow = null;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = AppMotion.shouldReduceMotion(context);
    final effectiveDuration = reduceMotion ? Duration.zero : duration;
    final activeKey = ValueKey<Object?>(swapKey ?? text);
    final Widget switcherChild = child != null
        ? KeyedSubtree(key: activeKey, child: child!)
        : Text(
            text!,
            key: activeKey,
            style: style,
            textAlign: textAlign,
            maxLines: maxLines,
            overflow: overflow,
          );

    return AnimatedSwitcher(
      duration: effectiveDuration,
      reverseDuration: effectiveDuration,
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
            final t = curve.transform(animation.value).clamp(0.0, 1.0);
            final dy = isIncoming
                ? distance * (1.0 - t)
                : -distance * (1.0 - t);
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
      child: switcherChild,
    );
  }
}

/// 数字逐位弹出动效 (`02-number-pop-in`)
///
/// 适用场景：Anlas 点数余额、计数器、参数数值更新。
/// 动画特征：每个字符独立入场，默认末尾两位按 70ms 步长交错延迟；
/// 空间位移使用 [AppMotionCurves.digitPop] 弹性过冲，透明度和模糊使用安全平滑曲线。
class AppNumberPopIn extends StatefulWidget {
  /// 待展示的数字或格式化字符串 (如 `"1,280"`、`"24"`)
  final String value;

  /// 文本样式
  final TextStyle? style;

  /// 单个字符动画时长，默认 [AppMotionDurations.numberPopIn] (500ms)
  final Duration duration;

  /// 交错延迟步长，默认 [AppMotionDurations.numberStagger] (70ms)
  final Duration staggerDelay;

  /// 入场位移距离，默认 [AppMotionDistances.base] (8.0)
  final double distance;

  /// 单位方向向量，默认 `Offset(0, 1)` (从下方升起)
  final Offset direction;

  /// 模糊半径，默认 [AppMotionBlurs.small] (2.0)
  final double blurSigma;

  /// 是否启用模糊，默认 true
  final bool enableBlur;

  /// 空间位移曲线，默认 [AppMotionCurves.digitPop] (仅限空间变换)
  final Curve spatialCurve;

  /// 是否仅对末尾两位字符做交错延迟 (对齐原配方小数/尾数节奏)；为 false 时全部逐位交错
  final bool staggerTrailingOnly;

  /// 首次挂载时是否播放入场动画，默认 false
  final bool animateOnMount;

  const AppNumberPopIn({
    super.key,
    required this.value,
    this.style,
    this.duration = AppMotionDurations.numberPopIn,
    this.staggerDelay = AppMotionDurations.numberStagger,
    this.distance = AppMotionDistances.base,
    this.direction = const Offset(0, 1),
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = false,
    this.spatialCurve = AppMotionCurves.digitPop,
    this.staggerTrailingOnly = true,
    this.animateOnMount = false,
  });

  @override
  State<AppNumberPopIn> createState() => _AppNumberPopInState();
}

class _AppNumberPopInState extends State<AppNumberPopIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;

  int get _charCount => widget.value.runes.length;

  int _staggerUnitsForIndex(int index, int total) {
    if (total <= 1) return 0;
    if (widget.staggerTrailingOnly) {
      if (index == total - 2) return 1;
      if (index == total - 1) return 2;
      return 0;
    }
    return index;
  }

  Duration _computeTotalDuration(int total) {
    if (total <= 1) return widget.duration;
    final maxUnits = widget.staggerTrailingOnly ? 2 : (total - 1);
    return widget.duration + widget.staggerDelay * maxUnits;
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _computeTotalDuration(_charCount),
      value: widget.animateOnMount ? 0.0 : 1.0,
    );
    if (widget.animateOnMount) {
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
    if (_reduceMotion) {
      _controller.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppNumberPopIn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final totalDuration = _computeTotalDuration(_charCount);
    if (_controller.duration != totalDuration) {
      _controller.duration = totalDuration;
    }
    if (oldWidget.value != widget.value) {
      if (_reduceMotion) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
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
    if (_reduceMotion) {
      return Text(widget.value, style: widget.style);
    }

    final chars = [
      for (final rune in widget.value.runes) String.fromCharCode(rune),
    ];
    final totalMs = _computeTotalDuration(chars.length).inMilliseconds;
    final charMs = widget.duration.inMilliseconds;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        // 动画完成后直接坍缩为单个 Text，避免常驻 Row 与逐字 Opacity 包装
        if (_controller.isCompleted) {
          return Text(widget.value, style: widget.style);
        }
        return Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            for (var i = 0; i < chars.length; i++)
              _buildDigit(chars[i], i, chars.length, totalMs, charMs),
          ],
        );
      },
    );
  }

  Widget _buildDigit(String ch, int index, int total, int totalMs, int charMs) {
    final delayMs =
        _staggerUnitsForIndex(index, total) *
        widget.staggerDelay.inMilliseconds;
    final double rawT;
    if (totalMs <= 0 || charMs <= 0) {
      rawT = 1.0;
    } else {
      final elapsedMs = _controller.value * totalMs - delayMs;
      rawT = (elapsedMs / charMs).clamp(0.0, 1.0);
    }

    // 空间变换允许过冲曲线；透明度与模糊严格限制在 [0, 1]
    final spatialT = widget.spatialCurve.transform(rawT);
    final safeT = AppMotionCurves.smoothOut.transform(rawT).clamp(0.0, 1.0);
    final dx = widget.direction.dx * widget.distance * (1.0 - spatialT);
    final dy = widget.direction.dy * widget.distance * (1.0 - spatialT);
    final sigma = widget.blurSigma * (1.0 - safeT);

    return Opacity(
      opacity: safeT,
      child: Transform.translate(
        offset: Offset(dx, dy),
        child: _maybeBlur(
          enableBlur: widget.enableBlur,
          sigma: sigma,
          child: Text(ch, style: widget.style),
        ),
      ),
    );
  }
}

/// 卡片/容器尺寸平滑自适应动效 (`01-card-resize`)
///
/// 适用场景：紧凑 <-> 展开态卡片、状态条动态伸缩。
/// 动画特征：300ms `smoothOut` 曲线平滑插值宽高。
class AppCardResize extends StatelessWidget {
  /// 子组件
  final Widget child;

  /// 缩放时长，默认 [AppMotionDurations.cardResize] (300ms)
  final Duration duration;

  /// 缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve curve;

  /// 尺寸变换锚点，默认 [Alignment.topCenter]
  final AlignmentGeometry alignment;

  /// 裁剪方式，默认 [Clip.hardEdge]
  final Clip clipBehavior;

  const AppCardResize({
    super.key,
    required this.child,
    this.duration = AppMotionDurations.cardResize,
    this.curve = AppMotionCurves.smoothOut,
    this.alignment = Alignment.topCenter,
    this.clipBehavior = Clip.hardEdge,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedDuration = AppMotion.resolveDuration(context, duration);
    // Flutter 的 RenderAnimatedSize 在 duration == Duration.zero 时会在
    // performLayout 期间同步触发 AnimationController 监听并调用 markNeedsLayout()，
    // 导致 Debug 断言崩溃；零时长（如开启减少动画）下直接返回静态子树等价且零开销。
    if (resolvedDuration <= Duration.zero) {
      return child;
    }
    return AnimatedSize(
      duration: resolvedDuration,
      curve: curve,
      alignment: alignment,
      clipBehavior: clipBehavior,
      child: child,
    );
  }
}

/// 条件面板滑动揭示动效 (`07-panel-reveal`)
///
/// 适用场景：条件展开的详情面板、高级参数子区、内联抽屉。
/// 动画特征：开启 400ms / 收起 350ms `smoothOut`，组合尺寸裁剪、位移、淡入淡出与可选 2px 轻模糊。
class AppPanelReveal extends StatefulWidget {
  /// 面板是否可见
  final bool visible;

  /// 面板内容（可为 null；收起过渡期间自动缓存最后一次非空子树直至收起完成）
  final Widget? child;

  /// 展开时长，默认 [AppMotionDurations.panelOpen] (400ms)
  final Duration openDuration;

  /// 收起时长，默认 [AppMotionDurations.panelClose] (350ms)
  final Duration closeDuration;

  /// 缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve curve;

  /// 收起反向缓动曲线；默认取 [curve] 的对称翻转 (`curve.flipped`)，
  /// 使收起与展开保持一致的「即时启动 + 柔和减速」手感，避免倒放 ease-out 造成前段卡滞与末尾突变。
  final Curve? reverseCurve;

  /// 垂直滑入距离，默认 [AppMotionDistances.large] (30.0)
  final double slideOffset;

  /// 模糊半径，默认 [AppMotionBlurs.small] (2.0)
  final double blurSigma;

  /// 是否启用模糊，默认 true
  final bool enableBlur;

  /// 是否同步动画化高度/宽度因子，默认 true
  final bool animateSize;

  /// 收起时是否保留内部子树 State，默认 false
  final bool maintainState;

  /// 展开方向轴，默认 [Axis.vertical]
  final Axis axis;

  /// 对齐方式，默认 [Alignment.topCenter]
  final AlignmentGeometry alignment;

  const AppPanelReveal({
    super.key,
    required this.visible,
    this.child,
    this.openDuration = AppMotionDurations.panelOpen,
    this.closeDuration = AppMotionDurations.panelClose,
    this.curve = AppMotionCurves.smoothOut,
    this.reverseCurve,
    this.slideOffset = AppMotionDistances.large,
    this.blurSigma = AppMotionBlurs.small,
    this.enableBlur = false,
    this.animateSize = true,
    this.maintainState = false,
    this.axis = Axis.vertical,
    this.alignment = Alignment.topCenter,
  });

  @override
  State<AppPanelReveal> createState() => _AppPanelRevealState();
}

class _AppPanelRevealState extends State<AppPanelReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late CurvedAnimation _curved;
  bool _reduceMotion = false;
  Widget? _cachedChild;

  static bool _isEmptyChild(Widget? child) =>
      child == null ||
      (child is SizedBox &&
          child.child == null &&
          child.width == 0.0 &&
          child.height == 0.0);

  CurvedAnimation _createCurved() => CurvedAnimation(
    parent: _controller,
    curve: widget.curve,
    reverseCurve: widget.reverseCurve ?? AppMotion.reverseCurve(widget.curve),
  );

  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        !widget.visible &&
        !widget.maintainState) {
      _cachedChild = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: widget.openDuration,
      reverseDuration: widget.closeDuration,
      value: widget.visible ? 1.0 : 0.0,
    );
    _controller.addStatusListener(_handleStatusChanged);
    _curved = _createCurved();
    if (!_isEmptyChild(widget.child) &&
        (widget.visible || widget.maintainState)) {
      _cachedChild = widget.child;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.value = widget.visible ? 1.0 : 0.0;
      if (!widget.visible && !widget.maintainState) {
        _cachedChild = null;
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppPanelReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.duration = widget.openDuration;
    _controller.reverseDuration = widget.closeDuration;
    if (oldWidget.curve != widget.curve ||
        oldWidget.reverseCurve != widget.reverseCurve) {
      _curved.dispose();
      _curved = _createCurved();
    }
    if (!_isEmptyChild(widget.child)) {
      _cachedChild = widget.child;
    } else if (!widget.visible &&
        (_reduceMotion || _controller.isDismissed) &&
        !widget.maintainState) {
      _cachedChild = null;
    }
    if (oldWidget.visible != widget.visible) {
      if (_reduceMotion) {
        _controller.value = widget.visible ? 1.0 : 0.0;
        if (!widget.visible && !widget.maintainState) {
          _cachedChild = null;
        }
      } else if (widget.visible) {
        _controller.forward();
      } else {
        _controller.reverse();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _curved.dispose();
    _controller.dispose();
    _cachedChild = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_reduceMotion) {
      if (!widget.visible && !widget.maintainState) {
        return const SizedBox.shrink();
      }
      return Visibility(
        visible: widget.visible,
        maintainState: widget.maintainState,
        child: widget.child ?? const SizedBox.shrink(),
      );
    }

    final effectiveChild = !_isEmptyChild(widget.child)
        ? widget.child
        : _cachedChild;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, innerChild) {
        final isDismissedHidden = _controller.isDismissed && !widget.visible;
        if ((isDismissedHidden && !widget.maintainState) ||
            innerChild == null) {
          return const SizedBox.shrink();
        }

        // FadeTransition 在 opacity == 1.0 时自动零 saveLayer，且保持 Element 树结构稳定不卸载子 State
        final t = _curved.value.clamp(0.0, 1.0);
        final offset = widget.axis == Axis.vertical
            ? Offset(0, widget.slideOffset * (1.0 - t))
            : Offset(widget.slideOffset * (1.0 - t), 0);
        final sigma = widget.blurSigma * (1.0 - t);

        Widget result = FadeTransition(
          opacity: _curved,
          child: Transform.translate(
            offset: offset,
            child: _maybeBlur(
              enableBlur: widget.enableBlur,
              sigma: sigma,
              child: innerChild,
            ),
          ),
        );

        if (widget.animateSize) {
          // 仅在展开/收起过渡期间裁剪防溢出；完全展开后释放裁剪，避免裁掉子组件的胶囊阴影或外发光。
          result = ClipRect(
            clipBehavior: t >= 1.0 ? Clip.none : Clip.hardEdge,
            child: Align(
              alignment: widget.alignment,
              heightFactor: widget.axis == Axis.vertical ? t : null,
              widthFactor: widget.axis == Axis.horizontal ? t : null,
              child: result,
            ),
          );
        }

        // 固定保留 ExcludeFocus + IgnorePointer 节点，避免 visible 切换时树形变化导致子树卸载重建，
        // 同时在收起过渡期间阻断键盘焦点与点击交互
        result = ExcludeFocus(
          excluding: !widget.visible,
          child: IgnorePointer(ignoring: !widget.visible, child: result),
        );

        if (widget.maintainState) {
          // 始终保持 Offstage + TickerMode 在外层，避免收起/展开切换节点类型导致子树卸载重建
          return Offstage(
            offstage: isDismissedHidden,
            child: TickerMode(enabled: !isDismissedHidden, child: result),
          );
        }

        return result;
      },
      child: effectiveChild,
    );
  }
}

/// 方向感知左右侧滑切页动效 (`08-page-side-by-side`)
///
/// 适用场景：设置页分栏切换、向导步骤页、列表 <-> 详情视图切换。
/// 根据 [index] 增减自动判定前进或后退方向，仅对当前新页做轻量入场滑入与透明度收拢，
/// 不叠放旧页避免透明底输入框产生文字残影。
class AppPageSideBySide extends StatefulWidget {
  /// 当前页面索引 (用于计算切换方向)
  final int index;

  /// 当前索引对应的页面内容
  final Widget child;

  /// 滑动与淡入时长，默认 [AppMotionDurations.quick] (150ms)
  final Duration duration;

  /// 缓动曲线，默认 [AppMotionCurves.smoothOut]
  final Curve curve;

  /// 水平位移距离，默认 [AppMotionDistances.base] (8.0)
  final double slideDistance;

  /// 模糊半径，默认 [AppMotionBlurs.medium] (3.0)
  final double blurSigma;

  /// 是否启用跨页模糊 (整页高频重建场景默认关闭以避免大图层 saveLayer 开销)
  final bool enableBlur;

  /// 叠放对齐方式，默认 [Alignment.topCenter] (保留兼容参数)
  final AlignmentGeometry alignment;

  const AppPageSideBySide({
    super.key,
    required this.index,
    required this.child,
    this.duration = AppMotionDurations.quick,
    this.curve = AppMotionCurves.smoothOut,
    this.slideDistance = AppMotionDistances.base,
    this.blurSigma = AppMotionBlurs.medium,
    this.enableBlur = false,
    this.alignment = Alignment.topCenter,
  });

  @override
  State<AppPageSideBySide> createState() => _AppPageSideBySideState();
}

class _AppPageSideBySideState extends State<AppPageSideBySide>
    with SingleTickerProviderStateMixin {
  static const double _enterStartOpacity = 0.78;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1.0,
  );
  bool _reduceMotion = false;
  int _direction = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(covariant AppPageSideBySide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.index != oldWidget.index) {
      _direction = widget.index > oldWidget.index ? 1 : -1;
      if (_reduceMotion) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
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
    final keyedChild = KeyedSubtree(
      key: ValueKey<int>(widget.index),
      child: widget.child,
    );
    if (_reduceMotion) {
      return ClipRect(child: keyedChild);
    }

    return ClipRect(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, innerChild) {
          final t = widget.curve.transform(_controller.value).clamp(0.0, 1.0);
          final opacity = _enterStartOpacity + (1.0 - _enterStartOpacity) * t;
          final dx = _direction * widget.slideDistance * (1.0 - t);
          final sigma = widget.blurSigma * (1.0 - t);
          return Opacity(
            opacity: opacity,
            child: Transform.translate(
              offset: Offset(dx, 0),
              child: _maybeBlur(
                enableBlur: widget.enableBlur,
                sigma: sigma,
                child: innerChild!,
              ),
            ),
          );
        },
        child: keyedChild,
      ),
    );
  }
}
