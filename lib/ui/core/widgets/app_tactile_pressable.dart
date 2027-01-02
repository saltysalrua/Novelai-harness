import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'package:novelai_harness/ui/core/theme/app_haptics.dart';
import 'package:novelai_harness/ui/core/theme/app_motion.dart';
import 'package:novelai_harness/ui/core/theme/app_tokens.dart';
import 'package:novelai_harness/ui/core/theme/theme_context_extensions.dart';

/// 方案 C 按压深度与 3D 方向倾斜层级预设 (L1–L4)
enum AppTactileTier {
  /// L1 微型/圆形按钮 (24–44dp)：按压更深，倾角 12°
  micro(
    pressScale: AppMotionScales.tactileL1,
    maxTiltDeg: AppMotionTilts.l1,
    defaultHaptic: AppHapticTier.light,
  ),

  /// L2 标准按钮/胶囊：按压缩放 0.93，倾角 8°
  button(
    pressScale: AppMotionScales.tactileL2,
    maxTiltDeg: AppMotionTilts.l2,
    defaultHaptic: AppHapticTier.light,
  ),

  /// L3 卡片/网格项/下拉触发器：按压缩放 0.955，倾角 7°
  card(
    pressScale: AppMotionScales.tactileL3,
    maxTiltDeg: AppMotionTilts.l3,
    defaultHaptic: AppHapticTier.light,
  ),

  /// L4 整行列表/标题栏：按压缩放 0.985，禁用 3D 倾斜 (0°)
  row(
    pressScale: AppMotionScales.tactileL4,
    maxTiltDeg: AppMotionTilts.l4,
    defaultHaptic: AppHapticTier.selection,
  );

  final double pressScale;
  final double maxTiltDeg;
  final AppHapticTier defaultHaptic;

  const AppTactileTier({
    required this.pressScale,
    required this.maxTiltDeg,
    required this.defaultHaptic,
  });
}

enum _PressPhase { idle, pressing, releasing }

/// 方案 C 苹果物理触感交互统一底座（直压到底 + 3D 方向倾斜 + 弹簧回正 + 分级触感）
///
/// 交互特征：
/// - 按下（PointerDown）：`45ms` 线性直达目标缩放与触点方向 3D 倾角，零水波纹、零外发光；
/// - 移动（PointerMove）：组件范围内倾角跟手平滑更新；滑出边界容差（24dp）或在滚动容器内
///   移动超过 `kTouchSlop` 时自动取消按压并回正，确保瀑布流/列表滚动零误触；
/// - 抬手（PointerUp / Cancel）：`360ms` `tactileBounce` 弹性回正至 `(1.0, 0, 0)`；
/// - 嵌套防冲突：按指针 ID 由内向外认领，子按钮消费按压时父级卡片不触发下沉；
/// - 全程仅驱动 `Transform` 合成层矩阵，零 `setState`、零重排，自动适配 `reduceMotion`。
class AppTactilePressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onPressedChanged;

  /// 触感层级预设，缺省为 [AppTactileTier.button] (L2)
  final AppTactileTier tier;

  /// 覆盖层级的按压缩放比例
  final double? pressScale;

  /// 覆盖层级的最大 3D 倾斜角度（度）
  final double? maxTiltDeg;

  /// 覆盖层级的触感反馈档位；传 [AppHapticTier.none] 静音
  final AppHapticTier? hapticTier;

  /// 是否启用交互
  final bool enabled;

  /// 是否启用鼠标点击光标
  final MouseCursor? cursor;

  /// 命中测试行为
  final HitTestBehavior hitTestBehavior;

  /// 滑出组件边界多少逻辑像素后自动取消按压态，默认 24dp
  final double cancelMargin;

  /// 是否允许在按下阶段向 [GestureDetector] 之外独立触发视觉反馈（如外部自有手势处理）
  final bool visualOnly;

  /// 可选外部焦点节点
  final FocusNode? focusNode;

  /// 是否自动获取焦点
  final bool autofocus;

  /// 焦点状态变化回调
  final ValueChanged<bool>? onFocusChange;

  /// 键盘焦点环圆角（缺省使用 [AppRadius.md]）
  final BorderRadius? focusBorderRadius;

  /// 无障碍语义标签
  final String? semanticLabel;

  /// 无障碍语义提示
  final String? semanticHint;

  /// 无障碍语义当前值
  final String? semanticValue;

  /// 是否声明为按钮角色
  final bool? semanticButton;

  /// 是否声明为选中状态
  final bool? semanticSelected;

  /// 是否声明为展开状态
  final bool? semanticExpanded;

  /// 是否声明为开关切换状态
  final bool? semanticToggled;

  /// 是否创建独立语义容器
  final bool semanticContainer;

  /// 是否屏蔽子树语义
  final bool excludeSemantics;

  const AppTactilePressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onPressedChanged,
    this.tier = AppTactileTier.button,
    this.pressScale,
    this.maxTiltDeg,
    this.hapticTier,
    this.enabled = true,
    this.cursor,
    this.hitTestBehavior = HitTestBehavior.opaque,
    this.cancelMargin = 24.0,
    this.visualOnly = false,
    this.focusNode,
    this.autofocus = false,
    this.onFocusChange,
    this.focusBorderRadius,
    this.semanticLabel,
    this.semanticHint,
    this.semanticValue,
    this.semanticButton,
    this.semanticSelected,
    this.semanticExpanded,
    this.semanticToggled,
    this.semanticContainer = false,
    this.excludeSemantics = false,
  });

  @override
  State<AppTactilePressable> createState() => _AppTactilePressableState();
}

class _AppTactilePressableState extends State<AppTactilePressable>
    with SingleTickerProviderStateMixin {
  /// 全局按指针 ID 认领表：Flutter 从最内层叶子节点向外层冒泡分发 PointerDown，
  /// 内层启用控件先认领 pointer，外层祖先见到已认领即跳过，彻底避免嵌套双下沉。
  static final Set<int> _claimedPointers = <int>{};

  late final AnimationController _controller;
  final ValueNotifier<int> _tiltTick = ValueNotifier<int>(0);
  late final Listenable _paintListenable;

  _PressPhase _phase = _PressPhase.idle;
  bool _pendingRelease = false;
  int? _activePointer;
  Offset _downGlobalPosition = Offset.zero;
  bool _insideScrollable = false;
  bool _reduceMotion = false;
  bool _showFocusHighlight = false;

  double _fromScale = 1.0;
  double _fromRotX = 0.0;
  double _fromRotY = 0.0;

  double _targetRotX = 0.0;
  double _targetRotY = 0.0;

  double get _effectivePressScale =>
      widget.pressScale ?? widget.tier.pressScale;

  double get _effectiveMaxTiltDeg =>
      widget.maxTiltDeg ?? widget.tier.maxTiltDeg;

  AppHapticTier get _effectiveHapticTier =>
      widget.hapticTier ?? widget.tier.defaultHaptic;

  bool get _isInteractive =>
      widget.enabled &&
      (widget.visualOnly || widget.onTap != null || widget.onLongPress != null);

  bool get _hasExplicitSemantics =>
      widget.semanticLabel != null ||
      widget.semanticHint != null ||
      widget.semanticValue != null ||
      widget.semanticButton != null ||
      widget.semanticSelected != null ||
      widget.semanticExpanded != null ||
      widget.semanticToggled != null ||
      widget.semanticContainer ||
      widget.excludeSemantics;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(
            vsync: this,
            duration: AppMotionDurations.tactilePress,
          )
          ..addListener(_handleTick)
          ..addStatusListener(_handleStatus);
    _paintListenable = Listenable.merge(<Listenable>[_controller, _tiltTick]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    _insideScrollable = Scrollable.maybeOf(context) != null;
    if (_reduceMotion && _phase != _PressPhase.idle) {
      _resetImmediate();
    }
  }

  @override
  void didUpdateWidget(covariant AppTactilePressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isInteractive && _activePointer != null) {
      _releasePointer(animate: !_reduceMotion);
    }
    if ((!_isInteractive || widget.visualOnly) && _showFocusHighlight) {
      _showFocusHighlight = false;
    }
  }

  @override
  void dispose() {
    _releaseClaimedPointer();
    _controller.removeListener(_handleTick);
    _controller.removeStatusListener(_handleStatus);
    _controller.dispose();
    _tiltTick.dispose();
    super.dispose();
  }

  void _handleTick() {
    if (_pendingRelease &&
        _phase == _PressPhase.pressing &&
        _controller.value >= AppExpressiveSprings.pressReleaseThreshold) {
      _pendingRelease = false;
      _beginReleaseAnimation();
    }
  }

  void _handleStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      if (_phase == _PressPhase.pressing && _pendingRelease) {
        _pendingRelease = false;
        _beginReleaseAnimation();
      } else if (_phase == _PressPhase.releasing) {
        _phase = _PressPhase.idle;
        _pendingRelease = false;
        _fromScale = 1.0;
        _fromRotX = 0.0;
        _fromRotY = 0.0;
        _targetRotX = 0.0;
        _targetRotY = 0.0;
      }
    }
  }

  void _releaseClaimedPointer() {
    final pointer = _activePointer;
    if (pointer != null) {
      _claimedPointers.remove(pointer);
      _activePointer = null;
    }
  }

  void _resetImmediate() {
    _releaseClaimedPointer();
    _controller.stop();
    _controller.value = 0.0;
    _phase = _PressPhase.idle;
    _pendingRelease = false;
    _fromScale = 1.0;
    _fromRotX = 0.0;
    _fromRotY = 0.0;
    _targetRotX = 0.0;
    _targetRotY = 0.0;
    widget.onPressedChanged?.call(false);
    _tiltTick.value++;
  }

  (double scale, double rotX, double rotY) _sampleCurrentTransform() {
    switch (_phase) {
      case _PressPhase.idle:
        return (1.0, 0.0, 0.0);
      case _PressPhase.pressing:
        final t = AppMotionCurves.tactilePress.transform(_controller.value);
        final scale = _fromScale + (_effectivePressScale - _fromScale) * t;
        final rotX = _fromRotX + (_targetRotX - _fromRotX) * t;
        final rotY = _fromRotY + (_targetRotY - _fromRotY) * t;
        return (scale, rotX, rotY);
      case _PressPhase.releasing:
        final t = AppMotionCurves.tactileBounce.transform(_controller.value);
        final scale = _fromScale + (1.0 - _fromScale) * t;
        final rotX = _fromRotX * (1.0 - t);
        final rotY = _fromRotY * (1.0 - t);
        return (scale, rotX, rotY);
    }
  }

  static bool _shouldDisableTiltForSize(Size size) {
    final aspectRatio = size.width / size.height;
    if (size.width >= AppMotionTilts.wideBarDisableWidth &&
        aspectRatio >= AppMotionTilts.wideBarDisableAspectRatio) {
      return true;
    }
    if (size.width >= AppMotionTilts.ultraWideDisableWidth &&
        aspectRatio >= AppMotionTilts.ultraWideDisableAspectRatio) {
      return true;
    }
    return false;
  }

  static double _clampAxisTiltRad(double desiredRad, double spanDp) {
    final halfSpan = spanDp * 0.5;
    if (halfSpan <= AppMotionTilts.maxEdgeDepthDp) return desiredRad;
    final maxAllowed = math.asin(
      (AppMotionTilts.maxEdgeDepthDp / halfSpan).clamp(0.0, 1.0),
    );
    return math.min(desiredRad, maxAllowed);
  }

  (double rotX, double rotY) _computeTilt(Offset localPosition) {
    if (_effectiveMaxTiltDeg <= 0.0) return (0.0, 0.0);
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return (0.0, 0.0);
    final size = renderBox.size;
    if (size.width <= 0 || size.height <= 0) return (0.0, 0.0);
    if (_shouldDisableTiltForSize(size)) return (0.0, 0.0);

    final nx = ((localPosition.dx / size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final ny = ((localPosition.dy / size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final baseMaxRad = _effectiveMaxTiltDeg * math.pi / 180.0;
    final maxRadX = _clampAxisTiltRad(baseMaxRad, size.height);
    final maxRadY = _clampAxisTiltRad(baseMaxRad, size.width);
    // Flutter setEntry(3, 2, +p) 坐标系下 +Z 指向屏幕内 (远离观察者，视觉缩小下沉)，
    // z' = y * sin(rotX) - x * sin(rotY)，与 CSS perspective(+Z 朝外) 恰好互为反号：
    // - 按左侧 (nx < 0) -> rotY > 0 -> 左侧 (x < 0) 获得 z' > 0 真实下沉
    // - 按下方 (ny > 0) -> rotX > 0 -> 下方 (y > 0) 获得 z' > 0 真实下沉
    final rotY = -nx * maxRadY;
    final rotX = ny * maxRadX;
    return (rotX, rotY);
  }

  bool _isWithinCancelBounds(Offset localPosition) {
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.hasSize) return false;
    final size = renderBox.size;
    final margin = widget.cancelMargin;
    return localPosition.dx >= -margin &&
        localPosition.dy >= -margin &&
        localPosition.dx <= size.width + margin &&
        localPosition.dy <= size.height + margin;
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_isInteractive) return;
    // 忽略鼠标右键/中键，仅响应左键或触控/触控笔
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    if (_claimedPointers.contains(event.pointer)) {
      return;
    }

    _claimedPointers.add(event.pointer);
    _activePointer = event.pointer;
    _downGlobalPosition = event.position;
    widget.onPressedChanged?.call(true);

    if (_reduceMotion) return;

    final (curScale, curRotX, curRotY) = _sampleCurrentTransform();
    final (nextRotX, nextRotY) = _computeTilt(event.localPosition);

    _fromScale = curScale;
    _fromRotX = curRotX;
    _fromRotY = curRotY;
    _targetRotX = nextRotX;
    _targetRotY = nextRotY;
    _pendingRelease = false;
    _phase = _PressPhase.pressing;

    _controller.duration = AppMotionDurations.tactilePress;
    _controller.forward(from: 0.0);
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (_activePointer != event.pointer) return;

    // 滚动容器内超过 kTouchSlop 立即取消按压，避免拖拽列表时卡片倾斜粘滞
    if (_insideScrollable &&
        (event.position - _downGlobalPosition).distance > kTouchSlop) {
      _releasePointer(animate: !_reduceMotion);
      return;
    }

    if (!_isWithinCancelBounds(event.localPosition)) {
      _releasePointer(animate: !_reduceMotion);
      return;
    }

    if (_reduceMotion || _phase != _PressPhase.pressing) return;

    final (nextRotX, nextRotY) = _computeTilt(event.localPosition);
    if ((nextRotX - _targetRotX).abs() > 0.002 ||
        (nextRotY - _targetRotY).abs() > 0.002) {
      _targetRotX = nextRotX;
      _targetRotY = nextRotY;
      // 已压到底时通过独立 tick 刷新矩阵，不重建子树
      if (!_controller.isAnimating) {
        _tiltTick.value++;
      }
    }
  }

  void _handlePointerUpOrCancel(PointerEvent event) {
    if (_activePointer != event.pointer) return;
    _releasePointer(animate: !_reduceMotion);
  }

  void _releasePointer({required bool animate}) {
    _releaseClaimedPointer();
    widget.onPressedChanged?.call(false);

    if (!animate || _phase == _PressPhase.idle) {
      _pendingRelease = false;
      _phase = _PressPhase.idle;
      _controller.stop();
      _controller.value = 0.0;
      _tiltTick.value++;
      return;
    }

    // 轻触快点若按压尚未推进到最小阈值，先让按压推进到位再弹性回正，避免手感被半路截断。
    if (_phase == _PressPhase.pressing &&
        _controller.isAnimating &&
        _controller.value < AppExpressiveSprings.pressReleaseThreshold) {
      _pendingRelease = true;
      return;
    }

    _pendingRelease = false;
    _beginReleaseAnimation();
  }

  void _beginReleaseAnimation() {
    final (curScale, curRotX, curRotY) = _sampleCurrentTransform();
    _fromScale = curScale;
    _fromRotX = curRotX;
    _fromRotY = curRotY;
    _targetRotX = 0.0;
    _targetRotY = 0.0;
    _phase = _PressPhase.releasing;

    _controller.duration = AppMotionDurations.tactileRelease;
    _controller.forward(from: 0.0);
  }

  void _handleTap() {
    if (!widget.enabled || widget.onTap == null) return;
    AppHaptics.trigger(_effectiveHapticTier);
    widget.onTap!();
  }

  void _handleLongPress() {
    if (!widget.enabled || widget.onLongPress == null) return;
    AppHaptics.medium();
    widget.onLongPress!();
  }

  void _handleFocusChange(bool hasFocus) {
    widget.onFocusChange?.call(hasFocus);
  }

  void _handleShowFocusHighlight(bool show) {
    if (_showFocusHighlight == show) return;
    setState(() => _showFocusHighlight = show);
  }

  @override
  Widget build(BuildContext context) {
    Widget content = AnimatedBuilder(
      animation: _paintListenable,
      builder: (context, child) {
        if (_reduceMotion || _phase == _PressPhase.idle) {
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity(),
            child: child,
          );
        }
        final (scale, rotX, rotY) = _sampleCurrentTransform();
        final Matrix4 matrix;
        if (rotX == 0.0 && rotY == 0.0) {
          matrix = Matrix4.diagonal3Values(scale, scale, 1.0);
        } else {
          matrix = Matrix4.identity()
            ..setEntry(3, 2, AppMotionTilts.perspective)
            ..rotateX(rotX)
            ..rotateY(rotY)
            ..multiply(Matrix4.diagonal3Values(scale, scale, 1.0));
        }
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: child,
        );
      },
      child: widget.child,
    );

    if (!widget.visualOnly) {
      content = GestureDetector(
        behavior: widget.hitTestBehavior,
        onTap: widget.enabled && widget.onTap != null ? _handleTap : null,
        onLongPress: widget.enabled && widget.onLongPress != null
            ? _handleLongPress
            : null,
        child: content,
      );
    }

    content = Listener(
      behavior: widget.hitTestBehavior,
      onPointerDown: _handlePointerDown,
      onPointerMove: _handlePointerMove,
      onPointerUp: _handlePointerUpOrCancel,
      onPointerCancel: _handlePointerUpOrCancel,
      child: content,
    );

    final effectiveCursor =
        widget.cursor ??
        (_isInteractive && !widget.visualOnly
            ? SystemMouseCursors.click
            : MouseCursor.defer);

    if (!widget.visualOnly) {
      // 始终保留外层焦点装饰框与 FocusableActionDetector 节点，避免 _isInteractive 或
      // _showFocusHighlight 切换改变子树深度导致子组件卸载重挂载。
      content = DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: (_isInteractive && _showFocusHighlight)
            ? BoxDecoration(
                borderRadius:
                    widget.focusBorderRadius ??
                    BorderRadius.circular(AppRadius.md),
                border: Border.all(
                  color: context.colors.borderFocus,
                  width: 2.0,
                ),
              )
            : const BoxDecoration(),
        child: content,
      );

      content = FocusableActionDetector(
        focusNode: widget.focusNode,
        autofocus: _isInteractive && widget.autofocus,
        enabled: _isInteractive,
        mouseCursor: effectiveCursor,
        onFocusChange: _handleFocusChange,
        onShowFocusHighlight: _handleShowFocusHighlight,
        actions: _isInteractive && widget.onTap != null
            ? <Type, Action<Intent>>{
                ActivateIntent: CallbackAction<ActivateIntent>(
                  onInvoke: (_) {
                    _handleTap();
                    return null;
                  },
                ),
                ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(
                  onInvoke: (_) {
                    _handleTap();
                    return null;
                  },
                ),
              }
            : null,
        child: content,
      );
    } else if (effectiveCursor != MouseCursor.defer) {
      content = MouseRegion(cursor: effectiveCursor, child: content);
    }

    if (!widget.visualOnly && _hasExplicitSemantics) {
      content = Semantics(
        container: widget.semanticContainer,
        excludeSemantics: widget.excludeSemantics,
        button: widget.semanticButton,
        enabled: _isInteractive,
        label: widget.semanticLabel,
        hint: widget.semanticHint,
        value: widget.semanticValue,
        selected: widget.semanticSelected,
        expanded: widget.semanticExpanded,
        toggled: widget.semanticToggled,
        child: content,
      );
    }

    return content;
  }
}

/// 图标语义微动类型（SF Symbols 风格）
enum AppTactileIconSemantic {
  none,
  settings,
  refresh,
  favorite,
  download,
  star,
  chevronRight,
}

/// 自动识别 [IconData] 对应的语义微动类型
AppTactileIconSemantic resolveTactileIconSemantic(IconData? icon) {
  if (icon == null) return AppTactileIconSemantic.none;
  if (icon == Icons.settings ||
      icon == Icons.settings_outlined ||
      icon == Icons.settings_rounded ||
      icon == Icons.tune ||
      icon == Icons.tune_rounded) {
    return AppTactileIconSemantic.settings;
  }
  if (icon == Icons.refresh ||
      icon == Icons.refresh_rounded ||
      icon == Icons.sync ||
      icon == Icons.sync_rounded ||
      icon == Icons.cloud_sync_outlined ||
      icon == Icons.autorenew ||
      icon == Icons.autorenew_rounded) {
    return AppTactileIconSemantic.refresh;
  }
  if (icon == Icons.favorite ||
      icon == Icons.favorite_border ||
      icon == Icons.favorite_rounded ||
      icon == Icons.favorite_outline ||
      icon == Icons.favorite_outline_rounded) {
    return AppTactileIconSemantic.favorite;
  }
  if (icon == Icons.download ||
      icon == Icons.download_rounded ||
      icon == Icons.download_outlined ||
      icon == Icons.file_download ||
      icon == Icons.file_download_outlined ||
      icon == Icons.save_alt ||
      icon == Icons.save_outlined ||
      icon == Icons.save_rounded) {
    return AppTactileIconSemantic.download;
  }
  if (icon == Icons.star ||
      icon == Icons.star_border ||
      icon == Icons.star_rounded ||
      icon == Icons.star_outline ||
      icon == Icons.star_outline_rounded) {
    return AppTactileIconSemantic.star;
  }
  if (icon == Icons.chevron_right ||
      icon == Icons.chevron_right_rounded ||
      icon == Icons.arrow_forward ||
      icon == Icons.arrow_forward_rounded ||
      icon == Icons.arrow_forward_ios ||
      icon == Icons.arrow_forward_ios_rounded ||
      icon == Icons.navigate_next ||
      icon == Icons.navigate_next_rounded ||
      icon == Icons.east ||
      icon == Icons.east_rounded) {
    return AppTactileIconSemantic.chevronRight;
  }
  return AppTactileIconSemantic.none;
}

/// 图标点击语义微动包装器（每次 [triggerCount] 递增触发一次轻量几何变换）
class AppTactileIconMotion extends StatefulWidget {
  final IconData? icon;
  final AppTactileIconSemantic? semantic;
  final int triggerCount;
  final Widget child;

  const AppTactileIconMotion({
    super.key,
    this.icon,
    this.semantic,
    required this.triggerCount,
    required this.child,
  });

  @override
  State<AppTactileIconMotion> createState() => _AppTactileIconMotionState();
}

class _AppTactileIconMotionState extends State<AppTactileIconMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _reduceMotion = false;

  AppTactileIconSemantic get _resolvedSemantic =>
      widget.semantic ?? resolveTactileIconSemantic(widget.icon);

  Duration _durationFor(AppTactileIconSemantic semantic) => switch (semantic) {
    AppTactileIconSemantic.refresh => AppMotionDurations.iconSemanticRefresh,
    AppTactileIconSemantic.download => AppMotionDurations.morphVisibility,
    AppTactileIconSemantic.chevronRight => AppMotionDurations.checkboxDraw,
    _ => AppMotionDurations.iconMicro,
  };

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: _durationFor(_resolvedSemantic),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.shouldReduceMotion(context);
    if (_reduceMotion) {
      _controller.stop();
      _controller.value = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant AppTactileIconMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    final semantic = _resolvedSemantic;
    final nextDuration = _durationFor(semantic);
    if (_controller.duration != nextDuration) {
      _controller.duration = nextDuration;
    }
    if (widget.triggerCount != oldWidget.triggerCount &&
        !_reduceMotion &&
        semantic != AppTactileIconSemantic.none) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// 对称脉冲曲线：0 -> 1 -> 0（用于旋转回正、弹跳放大、轻顿回弹）
  double _pulse(double v) => math.sin(v * math.pi);

  @override
  Widget build(BuildContext context) {
    final semantic = _resolvedSemantic;
    if (_reduceMotion || semantic == AppTactileIconSemantic.none) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        if (!_controller.isAnimating && _controller.value == 0.0) {
          return child!;
        }
        final v = _controller.value;
        switch (semantic) {
          case AppTactileIconSemantic.none:
            return child!;
          case AppTactileIconSemantic.settings:
            // 顺时针旋转 60° 后弹性回正
            final p = _pulse(v);
            final angle = (60.0 * math.pi / 180.0) * p;
            return Transform.rotate(angle: angle, child: child);
          case AppTactileIconSemantic.refresh:
            // 顺时针完整旋转 360°
            final t = AppMotionCurves.smoothOut.transform(v);
            return Transform.rotate(angle: 2.0 * math.pi * t, child: child);
          case AppTactileIconSemantic.favorite:
            // 心形弹跳 scale(1.0 -> 1.22 -> 1.0)
            final p = _pulse(v);
            final scale = 1.0 + 0.22 * p;
            return Transform.scale(scale: scale, child: child);
          case AppTactileIconSemantic.download:
            // 向下轻顿 3dp 后回弹
            final p = _pulse(v);
            return Transform.translate(
              offset: Offset(0, 3.0 * p),
              child: child,
            );
          case AppTactileIconSemantic.star:
            // 星标放大 1.2x + 旋转 14°
            final p = _pulse(v);
            final scale = 1.0 + 0.20 * p;
            final angle = (14.0 * math.pi / 180.0) * p;
            return Transform.rotate(
              angle: angle,
              child: Transform.scale(scale: scale, child: child),
            );
          case AppTactileIconSemantic.chevronRight:
            // 点击瞬间右推 4dp 后回弹
            final p = _pulse(v);
            return Transform.translate(
              offset: Offset(4.0 * p, 0),
              child: child,
            );
        }
      },
      child: widget.child,
    );
  }
}

/// 在不改变子组件布局尺寸的前提下，将指针命中测试区域对称扩展至至少 [minWidth] × [minHeight]。
///
/// 适用于紧凑工具栏或卡片顶栏中的小型交互控件（如 `AppIconButton`、`AppSwitch`、`AppCheckbox`），
/// 既满足 WCAG 2.2 SC 2.5.8 的 24×24 最小可点击热区，又不会撑大布局约束导致 `RenderFlex` 溢出。
class AppMinHitTarget extends SingleChildRenderObjectWidget {
  final double minWidth;
  final double minHeight;

  const AppMinHitTarget({
    super.key,
    this.minWidth = 24.0,
    this.minHeight = 24.0,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderAppMinHitTarget(minWidth: minWidth, minHeight: minHeight);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderObject renderObject,
  ) {
    if (renderObject is _RenderAppMinHitTarget) {
      renderObject
        ..minWidth = minWidth
        ..minHeight = minHeight;
    }
  }
}

class _RenderAppMinHitTarget extends RenderProxyBox {
  double minWidth;
  double minHeight;

  _RenderAppMinHitTarget({required this.minWidth, required this.minHeight});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (size.isEmpty) return false;
    final double dx = math.max(0.0, (minWidth - size.width) / 2.0);
    final double dy = math.max(0.0, (minHeight - size.height) / 2.0);
    if (dx == 0.0 && dy == 0.0) {
      return super.hitTest(result, position: position);
    }
    final Rect expandedRect = Rect.fromLTRB(
      -dx,
      -dy,
      size.width + dx,
      size.height + dy,
    );
    if (!expandedRect.contains(position)) {
      return false;
    }
    final Offset clampedPosition = Offset(
      position.dx.clamp(0.0, math.max(0.0, size.width - 0.001)),
      position.dy.clamp(0.0, math.max(0.0, size.height - 0.001)),
    );
    if (hitTestChildren(result, position: clampedPosition) ||
        hitTestSelf(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }
}
